//
//  AirBatteryApp.swift
//  AirBattery
//
//  Created by apple on 2023/9/4.
//
import AppKit
import SwiftUI
import WidgetKit
import UserNotifications
import IOBluetooth
import ServiceManagement
import Combine

let fd = FileManager.default
let ud = UserDefaults.standard
var statusBarItem: NSStatusItem!
var pinnedItems = [NSStatusItem]()
var netcastService: MultipeerService = MultipeerService(serviceType: "airbattery-nc")
let ncFolder = fd.urls(for: .libraryDirectory, in: .userDomainMask).first!.appendingPathComponent("Containers/\(AirBatteryModel.key)/Data/Documents/NearcastData")
let systemUUID = getMacDeviceUUID()
var dockWindow = AutoHideWindow()
var menuPopover = NSPopover()
let compactPopoverWidth: CGFloat = 328
var bluetoothSnapshotTimer: DispatchSourceTimer?
var iDeviceScanTimer: DispatchSourceTimer?
var pendingHIDWakeScan: DispatchWorkItem?
var isScreenLocked = false
var isDisplayAsleep = false
var isMenuPopoverOpen = false
var isBackgroundWorkPaused: Bool { BatteryCollectionState.shared.isPaused }

final class BackgroundWorkStatus: ObservableObject {
    static let shared = BackgroundWorkStatus()
    @Published var isPaused = false
    @Published var pausedOnBattery = false
}

// 暂停时取消上游计时器订阅，恢复后再连接，避免空转唤醒。
func activeBackgroundPublisher<P: Publisher>(_ publisher: P) -> AnyPublisher<P.Output, P.Failure> {
    BackgroundWorkStatus.shared.$isPaused.removeDuplicates()
        .map { paused -> AnyPublisher<P.Output, P.Failure> in
            if paused { return Empty().eraseToAnyPublisher() }
            return publisher.eraseToAnyPublisher()
        }
        .setFailureType(to: P.Failure.self)
        .switchToLatest()
        .eraseToAnyPublisher()
}
private let bluetoothSnapshotLock = NSLock()
private var isRefreshingBluetoothSnapshot = false

func isAccessoryBatteryReadingEnabled() -> Bool {
    ud.object(forKey: "readBTDevice") as? Bool ?? true
}

// 固定在菜单栏上的设备图标
func deviceStatusBarIcon(_ device: Device) -> NSImage {
    if let symbol = deviceSymbolName(device),
       let image = NSImage(systemSymbolName: symbol, accessibilityDescription: device.deviceName)?
           .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)) {
        return image
    }
    return NSImage(named: getDeviceIcon(device))!.resized(to: NSSize(width: 17, height: 17))
}


// 菜单打开时快速读取，关闭时降低频率；锁屏或屏幕休眠时完全停止。
var liveBatteryTimer: DispatchSourceTimer?

func startLiveBatteryTimer(menuIsOpen: Bool) {
    guard !isBackgroundWorkPaused, isAccessoryBatteryReadingEnabled() else { return }
    let timer: DispatchSourceTimer
    if let existing = liveBatteryTimer {
        timer = existing
    } else {
        let queue = DispatchQueue(label: "com.wm1634208243.OpenAirBattery.liveBattery", qos: .utility)
        let created = DispatchSource.makeTimerSource(queue: queue)
        created.setEventHandler { MagicBattery.shared.readLiveBatteries() }
        created.resume()
        liveBatteryTimer = created
        timer = created
    }
    let interval = LiveBatteryPolling.interval(menuIsOpen: menuIsOpen)
    timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(1))
}

func startBluetoothSnapshotTimer(menuIsOpen: Bool) {
    guard !isBackgroundWorkPaused, isAccessoryBatteryReadingEnabled() else { return }
    let timer: DispatchSourceTimer
    if let existing = bluetoothSnapshotTimer {
        timer = existing
    } else {
        let queue = DispatchQueue(label: "com.wm1634208243.OpenAirBattery.bluetoothSnapshot", qos: .utility)
        let created = DispatchSource.makeTimerSource(queue: queue)
        created.setEventHandler { refreshBluetoothSnapshot() }
        created.resume()
        bluetoothSnapshotTimer = created
        timer = created
    }
    let interval = BluetoothSnapshotPolling.interval(menuIsOpen: menuIsOpen)
    timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(2))
}

func configureIDeviceScanTimer(scanImmediately: Bool = false) {
    guard !isBackgroundWorkPaused, (ud.object(forKey: "readIDevice") as? Bool ?? true) else {
        iDeviceScanTimer?.cancel()
        iDeviceScanTimer = nil
        return
    }

    if iDeviceScanTimer == nil {
        let queue = DispatchQueue(label: "com.wm1634208243.OpenAirBattery.iDeviceScan", qos: .utility)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { IDeviceBattery.shared.scanDevices() }
        timer.schedule(deadline: .now() + IDeviceScanPolling.minimumInterval,
                       repeating: IDeviceScanPolling.minimumInterval,
                       leeway: .seconds(10))
        timer.resume()
        iDeviceScanTimer = timer
    }

    if scanImmediately { IDeviceBattery.shared.scanDevices(force: true) }
}

func setBluetoothSnapshotMenuIsOpen(_ isOpen: Bool) {
    isMenuPopoverOpen = isOpen
    guard !isBackgroundWorkPaused else { return }
    updateBluetoothFeaturePolling()
    bleBattery.configureScanning(menuIsOpen: isOpen, scanImmediately: isOpen)
}

func updateBluetoothFeaturePolling() {
    guard !isBackgroundWorkPaused else { return }
    if isAccessoryBatteryReadingEnabled() {
        startLiveBatteryTimer(menuIsOpen: isMenuPopoverOpen)
        startBluetoothSnapshotTimer(menuIsOpen: isMenuPopoverOpen)
    } else {
        liveBatteryTimer?.cancel()
        liveBatteryTimer = nil
        bluetoothSnapshotTimer?.cancel()
        bluetoothSnapshotTimer = nil
    }
    bleBattery.updateFeatureState(menuIsOpen: isMenuPopoverOpen)
    btdBattery.updateFeatureState()
}

func refreshBluetoothSnapshot() {
    guard let token = BatteryCollectionState.shared.token, isAccessoryBatteryReadingEnabled() else { return }
    bluetoothSnapshotLock.lock()
    guard !isRefreshingBluetoothSnapshot else {
        bluetoothSnapshotLock.unlock()
        return
    }
    isRefreshingBluetoothSnapshot = true
    bluetoothSnapshotLock.unlock()

    // 附件电源读取独立执行，profiler 失败时仍能刷新耳机和鼠标。
    MagicBattery.shared.getAccessoryPowerSources()
    AirBatteryModel.writeData()
    SPBluetoothDataModel.shared.refeshData { _ in
        defer {
            bluetoothSnapshotLock.lock()
            isRefreshingBluetoothSnapshot = false
            bluetoothSnapshotLock.unlock()
        }
        BatteryCollectionState.shared.performIfActive(token: token) {
            MagicBattery.shared.getAirpods()
            MagicBattery.shared.getOtherBTBattery(readAccessories: false)
            AirBatteryModel.writeData()
        }
    } error: {
        bluetoothSnapshotLock.lock()
        isRefreshingBluetoothSnapshot = false
        bluetoothSnapshotLock.unlock()
    }
}

func stopBackgroundPolling() {
    guard !isBackgroundWorkPaused else { return }
    BatteryCollectionState.shared.setPaused(true)
    pendingHIDWakeScan?.cancel()
    pendingHIDWakeScan = nil
    liveBatteryTimer?.cancel()
    liveBatteryTimer = nil
    bluetoothSnapshotTimer?.cancel()
    bluetoothSnapshotTimer = nil
    iDeviceScanTimer?.cancel()
    iDeviceScanTimer = nil
    bleBattery.pauseScanning()
    btdBattery.pauseScanning()
    InternalBatteryMonitor.shared.pause()
    cancelCollectionProcesses()
    netcastService.stop()
}

func resumeBackgroundPolling() {
    guard isBackgroundWorkPaused else { return }
    BatteryCollectionState.shared.setPaused(false)
    updateBluetoothFeaturePolling()
    configureIDeviceScanTimer(scanImmediately: true)
    bleBattery.resumeScanning(menuIsOpen: isMenuPopoverOpen)
    btdBattery.resumeScanning()
    InternalBatteryMonitor.shared.resume()
    if ud.bool(forKey: "nearCast"), !(ud.string(forKey: "ncGroupID") ?? "").isEmpty {
        netcastService.resume()
    }
    refreshBluetoothSnapshot()
    let work = DispatchWorkItem {
        guard !isBackgroundWorkPaused, ud.bool(forKey: "readBTHID") else { return }
        LogReader.shared.run(.wake)
    }
    pendingHIDWakeScan = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
}

func updateBackgroundPollingState() {
    let extremePowerSaving = ud.bool(forKey: "extremePowerSaving")
    let batteryPaused = extremePowerSaving && ExternalPowerMonitor.shared.isOnBattery
    let shouldPause = BackgroundWorkPolicy.shouldPause(isScreenLocked: isScreenLocked,
                                                       isDisplayAsleep: isDisplayAsleep,
                                                       extremePowerSaving: extremePowerSaving,
                                                       isOnBattery: ExternalPowerMonitor.shared.isOnBattery)
    if shouldPause {
        stopBackgroundPolling()
    } else {
        resumeBackgroundPolling()
    }
    let status = BackgroundWorkStatus.shared
    status.pausedOnBattery = batteryPaused
    status.isPaused = shouldPause
    statusBarItem?.button?.toolTip = batteryPaused ? "On battery power — collection paused".local : "OpenAirBattery"
}
let bleBattery = BLEBattery()
let btdBattery = BTDBattery()
var updateDelay = 1
var keepAliveActivity: NSObjectProtocol? = nil

@main
struct AirBatteryApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    init() {
        registerNotificationCategory()
    }
    
    var body: some Scene {
        Settings {
            SettingsView()
                .background(
                    WindowAccessor(
                        onWindowOpen: { w in
                            if let w = w {
                                //w.level = .floating
                                w.titlebarSeparatorStyle = .none
                                guard let nsSplitView = findNSSplitVIew(view: w.contentView),
                                      let controller = nsSplitView.delegate as? NSSplitViewController else { return }
                                controller.splitViewItems.first?.canCollapse = false
                                controller.splitViewItems.first?.minimumThickness = 175
                                controller.splitViewItems.first?.maximumThickness = 175
                                w.orderFront(nil)
                            }
                        })
                )
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate, UNUserNotificationCenterDelegate {
    //static let shared = AppDelegate()
    @AppStorage("showOn") var showOn = "sbar"
    @AppStorage("machineType") var machineType = "mac"
    @AppStorage("deviceName") var deviceName = "Mac"
    @AppStorage("ncGroupID") var ncGroupID = ""
    @AppStorage("nearCast") var nearCast = false
    @AppStorage("launchAtLogin") var launchAtLogin = false
    @AppStorage("intBattOnStatusBar") var intBattOnStatusBar = false
    @AppStorage("batteryPercent") var batteryPercent = "outside"
    @AppStorage("alertSound") var alertSound = true
    @AppStorage("readBTHID") var readBTHID = true
    @AppStorage("hideLevel") var hideLevel = 90
    @AppStorage("disappearTime") var disappearTime = 20
    @AppStorage("whitelistMode") var whitelistMode = false
    @AppStorage("iosBatteryStyle") var iosBatteryStyle = false
    @AppStorage("updateInterval") var updateInterval = 1
    @AppStorage("carouselMode") var carouselMode = true
    
    //加载旧版设置项
    @AppStorage("alertLevel") var alertLevel = 10
    @AppStorage("fullyLevel") var fullyLevel = 100
    
    //var statusMenu: NSMenu = NSMenu()
    var menu: NSMenu = NSMenu()
    var startTime = Date()
    let nc = NSWorkspace.shared.notificationCenter
    var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        
        if response.actionIdentifier == "DELAY_30_MIN" {
            let deviceName = response.notification.request.content.userInfo["customInfo"] as? String ?? ""
            lowPowerNoteDelay[deviceName] = Date().timeIntervalSince1970 + 1800
        }
        completionHandler()
    }
    
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // 用户点击 Dock 图标时会调用这个方法
        if showOn == "sbar" || showOn == "none" {
            openSettingPanel()
            return false
        }
        if dockWindow.isVisible {
            dockWindow.orderOut(nil)
        } else {
            var allDevices = AirBatteryModel.getAll()
            let ibStatus = InternalBattery.status
            if ibStatus.hasBattery && showThisMacInList { allDevices.insert(ib2ab(ibStatus), at: 0) }
            let contentViewSwiftUI = popover(fromDock: true, allDevice: allDevices)
            let contentView = NSHostingView(rootView: contentViewSwiftUI)
            let hiddenRow = AirBatteryModel.getBlackList().count > 0 ? 1 : 0
            let allNearcast = getFiles(withExtension: "json", in: ncFolder)
            var ncCount = 0
            var ncDeviceCount = 0
            for jsonUrl in allNearcast {
                let count = AirBatteryModel.ncGetAll(url: jsonUrl).count
                if count != 0 {
                    ncCount += 7
                    ncDeviceCount += count
                }
            }
            let menuHeight = CGFloat((max(max(allDevices.count,1)+ncDeviceCount,1)+hiddenRow)*44+30+ncCount)
            let mouse = NSEvent.mouseLocation
            var menuX = mouse.x
            var menuY = mouse.y
            if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
                let visibleFrame = screen.visibleFrame
                var dockOrientation = "bottom"
                if let defaults = UserDefaults(suiteName: "com.apple.dock"), let orientation = defaults.string(forKey: "orientation") { dockOrientation = orientation }
                switch dockOrientation {
                case "bottom":
                    // Dock 位于屏幕底部
                    //menuX = menuX + 186 > visibleFrame.maxX ? visibleFrame.maxX - 362 : menuX - 176
                    if menuX + 170 > visibleFrame.maxX {
                        menuX = visibleFrame.maxX - 330
                    } else if menuX - 150 < visibleFrame.minX {
                        menuX = visibleFrame.minX + 10
                    } else {
                        menuX = menuX - 160
                    }
                    menuY = max(menuY, visibleFrame.origin.y) + 20
                case "right":
                    // Dock 位于屏幕右侧
                    menuX = menuX + compactPopoverWidth > visibleFrame.maxX ? visibleFrame.maxX - compactPopoverWidth - 20 : menuX + 10
                    menuY = max(menuY - menuHeight/2, visibleFrame.origin.y)
                case "left":
                    // Dock 位于屏幕左侧
                    menuX = menuX + compactPopoverWidth > visibleFrame.maxX ? visibleFrame.maxX - compactPopoverWidth - 20 : menuX
                    menuX = menuX < visibleFrame.origin.x ? visibleFrame.origin.x + 20 : menuX + 10
                    menuY = max(menuY - menuHeight/2, visibleFrame.origin.y)
                default:
                    print("⚠️ Failed to get Dock orientation!")
                }
            }
            contentView.frame = NSRect(x: menuX, y: menuY, width: compactPopoverWidth, height: menuHeight)
            dockWindow = AutoHideWindow(contentRect: contentView.frame, styleMask: [.fullSizeContentView], backing: .buffered, defer: false)
            dockWindow.title = "OpenAirBattery Dock Window"
            dockWindow.level = .popUpMenu
            dockWindow.contentView = contentView
            dockWindow.isOpaque = false
            dockWindow.backgroundColor = NSColor.clear
            dockWindow.contentView?.wantsLayer = true
            dockWindow.contentView?.layer?.cornerRadius = 7
            dockWindow.contentView?.layer?.masksToBounds = true
            dockWindow.makeKeyAndOrderFront(nil)
        }
        return true
    }
    
    func applicationWillFinishLaunching(_ notification: Notification) {
        // default defaults (used if not set)
        ud.register(
            defaults: [
                "showOn": "sbar",
                "machineType": "mac",
                "deviceName": "Mac",
                "launchAtLogin": false,
                "intBattOnStatusBar": true,
                "deviceOnWidget": "",
                "updateInterval": 1,
                "widgetInterval": 0,
                "hideLevel": 90,
                "nearCast": false,
                "extremePowerSaving": false,
                "readBTHID": true,
                "whitelistMode": false,
                "neverRemindMe": [String]()
            ]
        )
        
        updateDelay = updateInterval
        machineType = getMacDeviceType()
        deviceName = getMacDeviceName()
        ExternalPowerMonitor.shared.onChange = { updateBackgroundPollingState() }
        ExternalPowerMonitor.shared.start()
        if !isBackgroundWorkPaused { InternalBattery.status = getPowerState() }
        
        if showOn == "dock" || showOn == "both" { NSApp.setActivationPolicy(.regular) }
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds, .withTimeZone]
        menu.addItem(withTitle:"Settings...".local, action: #selector(openSetting), keyEquivalent: "")
        menu.addItem(withTitle:"About OpenAirBattery".local, action: #selector(openAbout), keyEquivalent: "")
        
        //处理旧版偏好设置
        if let alertList = (ud.object(forKey: "alertList") ?? []) as? [String] {
            let alerts: [btAlert] = alertList.map({
                btAlert(name: $0, full: fullyLevel == 100 ? 99 : fullyLevel, fullOn: true, fullSound: alertSound, low: alertLevel, lowOn: true, lowSound: alertSound)
            })
            ud.set([], forKey: "alertList")
            ud.set(object: alerts, forKey: "alertList")
        }
        
        if !fd.fileExists(atPath: ncFolder.path) {
            do {
                try fd.createDirectory(at: ncFolder, withIntermediateDirectories: true, attributes: nil)
                print("ℹ️ Folder created at: \(ncFolder.path)")
            } catch {
                print("⚠️ Failed to create folder: \(error)")
            }
        } else {
            let oldFiles = getFiles(withExtension: "json", in: ncFolder)
            for url in oldFiles { try? fd.removeItem(at: url) }
        }
        
        startTime = Date()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(onDisplayWake(_:)),
                                                          name: NSWorkspace.screensDidWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(onDisplaySleep(_:)),
                                                          name: NSWorkspace.screensDidSleepNotification, object: nil)
        let distributedCenter = DistributedNotificationCenter.default()
        distributedCenter.addObserver(self, selector: #selector(onScreenLocked(_:)),
                                      name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        distributedCenter.addObserver(self, selector: #selector(onScreenUnlocked(_:)),
                                      name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
        IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceIsConnected(notification:fromDevice:)))
        if let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for device in devices where device.isConnected() { registerDisconnectNotification(for: device) }
        }
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURLEvent(_:replyEvent:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
        //if let window = NSApplication.shared.windows.first { window.close() }
        launchAtLogin = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.wm1634208243.OpenAirBatteryHelper" }
        print("⚙️ Launch OpenAirBattery at login = \(launchAtLogin)")
        print("⚙️ Icon mode = \(showOn)")
        if ncGroupID != "" { if nearCast && !isBackgroundWorkPaused { netcastService.resume() } }
        // 异步初始化蓝牙快照，避免 system_profiler 阻塞启动，同时在结果返回后刷新设备列表。
        refreshBluetoothSnapshot()
        
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error { print("⚠️ Notification authorization denied: \(error.localizedDescription)") }
        }
        UNUserNotificationCenter.current().delegate = self
        
        bleBattery.startScan()
        btdBattery.startScan()
        MagicBattery.shared.startScan()
        IDeviceBattery.shared.startScan()
        configureIDeviceScanTimer()
        startLiveBatteryTimer(menuIsOpen: false)
        startBluetoothSnapshotTimer(menuIsOpen: false)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard !isBackgroundWorkPaused else { return }
            AirBatteryModel.writeData()
            _ = AirBatteryModel.singleDeviceName()
            WidgetCenter.shared.reloadAllTimelines()
        }
        
        //menu.delegate = self
        //statusMenu.delegate = self
        statusBarItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        //statusBarItem.menu = statusMenu
        if let button = statusBarItem.button {
            button.target = self
            let ib = InternalBattery.status
            let iconView = NSHostingView(rootView: mainBatteryView())
            if ib.hasBattery && intBattOnStatusBar {
                iconView.frame = NSRect(x: 0, y: 0, width: 42, height: 21.5)
            } else {
                iconView.frame = NSRect(x: 0, y: 0, width: 28, height: 21.5)
            }
            button.image = NSImage()
            button.addSubview(iconView)
            button.frame = iconView.frame
            button.action = #selector(togglePopover(_ :))
        }
        statusBarItem.isVisible = !(showOn == "dock" || showOn == "none")
        updateBackgroundPollingState()
        NSApp.dockTile.contentView = NSHostingView(rootView: MultiBatteryView())
        NSApp.dockTile.display()
        if nearCast {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                netcastService.refeshAll()
            }
        }
    }
    
    func applicationDidFinishLaunching(_ aNotification: Notification) {
        if !isBackgroundWorkPaused { InternalBatteryMonitor.shared.start() }
        let opts: ProcessInfo.ActivityOptions = [.automaticTerminationDisabled, .suddenTerminationDisabled]
        keepAliveActivity = ProcessInfo.processInfo.beginActivity(options: opts, reason: "OpenAirBattery menu bar monitoring")

        if showOn == "dock" || showOn == "both" {
            let tipID = "ab.docktile-power.note"
            let never = ud.object(forKey: "neverRemindMe") as! [String]
            if !never.contains(tipID) {
                let alert = createAlert(title: "OpenAirBattery Tips".local, message: "Displaying OpenAirBattery on the Dock will consume more power, it is better to use Menu Bar mode or Widgets.".local, button1: "Don't remind me again", button2: "OK")
                if alert.runModal() == .alertFirstButtonReturn { ud.setValue(never + [tipID], forKey: "neverRemindMe") }
            }
        }
        
        if readBTHID {
            let tipID = "ab.third-party-device.note"
            let never = ud.object(forKey: "neverRemindMe") as! [String]
            if !never.contains(tipID) {
                let alert = createAlert(title: "OpenAirBattery Tips".local, message: "If some of your devices shows battery level in the Bluetooth menu, but OpenAirBattery doesn't find it. Try disconnecting and reconnecting it, and wait a few minutes.".local, button1: "Don't remind me again", button2: "OK")
                if alert.runModal() == .alertFirstButtonReturn { ud.setValue(never + [tipID], forKey: "neverRemindMe") }
            }
            // Bootstrap Enhanced HID scan incrementally with a short initial window
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                LogReader.shared.run(.bootstrap)
            }
        }
    }
    
    func applicationWillTerminate(_ notification: Notification) {
        if let act = keepAliveActivity { ProcessInfo.processInfo.endActivity(act) }

        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        ExternalPowerMonitor.shared.stop()
        stopBackgroundPolling()
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                    willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
    
    @objc func onDisplayWake(_ notification: Notification) {
        DispatchQueue.main.async {
            isDisplayAsleep = false
            updateBackgroundPollingState()
        }
    }

    @objc func onDisplaySleep(_ notification: Notification) {
        DispatchQueue.main.async {
            isDisplayAsleep = true
            updateBackgroundPollingState()
        }
    }

    @objc func onScreenLocked(_ notification: Notification) {
        DispatchQueue.main.async {
            isScreenLocked = true
            updateBackgroundPollingState()
        }
    }

    @objc func onScreenUnlocked(_ notification: Notification) {
        DispatchQueue.main.async {
            isScreenLocked = false
            updateBackgroundPollingState()
        }
    }
    
    @objc func deviceIsConnected(notification: IOBluetoothUserNotification, fromDevice device: IOBluetoothDevice) {
        registerDisconnectNotification(for: device)
        guard !isBackgroundWorkPaused else { return }
        if readBTHID {
            let now = Date()
            if now.timeIntervalSince(startTime) >= 10 {
                if let name = device.name, let macAdd = device.addressString {
                    if AirBatteryModel.checkIfBlocked(name: name) { return }
                    //if let prefix = getFirstNCharacters(of: macAdd, count: 8) {
                        print("ℹ️ \(name) (\(macAdd)) connected")
                        DispatchQueue.global(qos: .background).async {
                            usleep(2500000)
                            guard !isBackgroundWorkPaused else { return }
                            //if !appleMacPrefix.contains(prefix) {
                            if !device.isAppleDevice {
                                SPBluetoothDataModel.shared.refeshData { _ in
                                    LogReader.shared.run(.connect)
                                    MagicBattery.shared.getIOBTBattery()
                                    MagicBattery.shared.getOtherBTBattery()
                                }
                            } else {
                                if let device = AirBatteryModel.getByName(name) {
                                    if ["Trackpad", "Keyboard", "MMouse", "Mouse"].contains(device.deviceType) {
                                        SPBluetoothDataModel.shared.refeshData { _ in MagicBattery.shared.scanDevices() }
                                    }
                                } else {
                                    SPBluetoothDataModel.shared.refeshData { _ in MagicBattery.shared.scanDevices() }
                                }
                            }
                        }
                    //}
                }
            }
        }
    }

    private func registerDisconnectNotification(for device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        let key = address.replacingOccurrences(of: "-", with: ":").uppercased()
        guard disconnectNotifications[key] == nil else { return }
        if let registration = device.register(forDisconnectNotification: self, selector: #selector(deviceIsDisconnected(notification:fromDevice:))) {
            disconnectNotifications[key] = registration
        }
    }

    @objc func deviceIsDisconnected(notification: IOBluetoothUserNotification, fromDevice device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        let normalizedAddress = address.replacingOccurrences(of: "-", with: ":").uppercased()
        if let registration = disconnectNotifications.removeValue(forKey: normalizedAddress) {
            registration.unregister()
        }
        guard !isBackgroundWorkPaused else { return }
        guard disappearTime == 0 else { return }
        AirBatteryModel.removeDevice(deviceID: normalizedAddress, deviceName: device.name ?? "")
        AirBatteryModel.removeDevice(deviceID: address, deviceName: device.name ?? "")
        AirBatteryModel.writeData()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /*func menuWillOpen(_ menu: NSMenu) {
        dockWindow.orderOut(nil)
        var allDevices = AirBatteryModel.getAll()
        let ibStatus = InternalBattery.status
        if ibStatus.hasBattery && showThisMacInList { allDevices.insert(ib2ab(ibStatus), at: 0) }
        let contentViewSwiftUI = popover(fromDock: false, allDevice: allDevices)
        let contentView = NSHostingView(rootView: contentViewSwiftUI)
        let hiddenRow = AirBatteryModel.getBlackList().count > 0 ? 1 : 0
        let allNearcast = getFiles(withExtension: "json", in: ncFolder)
        var ncCount = 0
        var ncDeviceCount = 0
        for jsonUrl in allNearcast {
            let count = AirBatteryModel.ncGetAll(url: jsonUrl).count
            if count != 0 {
                ncCount += 7
                ncDeviceCount += count
            }
        }
        contentView.frame = NSRect(x: 0, y: 0, width: compactPopoverWidth, height: (max(max(allDevices.count,1)+ncDeviceCount,1)+hiddenRow)*37+20+ncCount)
        let menuItem = NSMenuItem()
        menuItem.view = contentView
        statusMenu.removeAllItems()
        statusMenu.addItem(menuItem)
    }*/
    
    @objc func togglePopover(_ sender: Any?) {
        if let button = statusBarItem.button, !menuPopover.isShown {
            var allDevices = AirBatteryModel.getAll()
            let ibStatus = InternalBattery.status
            if ibStatus.hasBattery && showThisMacInList { allDevices.insert(ib2ab(ibStatus), at: 0) }
            let contentView = NSHostingController(rootView: popover(fromDock: false, allDevice: allDevices))
            // NSPopover hosts SwiftUI separately from Settings; inherit the current system appearance
            // so semantic foreground colors remain readable over the menu material in both modes.
            menuPopover.appearance = NSApp.effectiveAppearance
            menuPopover.delegate = self
            menuPopover.setValue(true, forKeyPath: "shouldHideAnchor")
            menuPopover.contentViewController = contentView
            menuPopover.behavior = .transient
            var bound = button.bounds
            if getMenuBarHeight() == 24.0 { bound.origin.y -= 6 }
            menuPopover.show(relativeTo: bound, of: button, preferredEdge: .minY)
            setBluetoothSnapshotMenuIsOpen(true)
            refreshBluetoothSnapshot()
            //menuPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            menuPopover.contentViewController?.view.window?.makeKeyAndOrderFront(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        setBluetoothSnapshotMenuIsOpen(false)
    }
    
    @objc func handleURLEvent(_ event: NSAppleEventDescriptor, replyEvent: NSAppleEventDescriptor) {
        if let urlString = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
           let url = URL(string: urlString) {
            if url.scheme == "openairbattery"{
                switch url.host {
                case "writedata" :
                    print("Writing data to disk...")
                    AirBatteryModel.writeData()
                case "reloadwingets" :
                    print("Reloading all widgets...")
                    AirBatteryModel.writeData()
                    WidgetCenter.shared.reloadAllTimelines()
                default: print("Unknow command!")
                }
            }
        }
    }
     
    @objc func openAbout() {
        openAboutPanel()
    }
    
    @objc func openSetting() {
        openSettingPanel()
    }
    
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        dockWindow.orderOut(nil)
        return menu
    }
}

class NNSWindow: NSWindow {
    override var canBecomeKey: Bool {
        return true
    }
}

class AutoHideWindow: NSWindow {
    override var canBecomeKey: Bool {
        return true
    }
    
    override func resignKey() {
        super.resignKey()
        self.orderOut(nil)
    }
}

extension NSImage {
    func resized(to maxSize: NSSize) -> NSImage {
        let aspectWidth = maxSize.width / self.size.width
        let aspectHeight = maxSize.height / self.size.height
        let aspectRatio = min(aspectWidth, aspectHeight)
        
        let newSize = NSSize(width: self.size.width * aspectRatio, height: self.size.height * aspectRatio)
        
        let newImage = NSImage(size: newSize)
        newImage.lockFocus()
        self.draw(in: NSRect(origin: .zero, size: newSize),
                  from: NSRect(origin: .zero, size: self.size),
                  operation: .sourceOver,
                  fraction: 1.0)
        newImage.unlockFocus()
        
        return newImage
    }
}

public extension UserDefaults {
    func set<T: Codable>(object: T, forKey: String) {
        if let jsonData = try? JSONEncoder().encode(object) {
            set(jsonData, forKey: forKey)
        }
    }
    
    func get<T: Codable>(objectType: T.Type, forKey: String) -> T? {
        guard let result = value(forKey: forKey) as? Data else {
            return nil
        }

        return try? JSONDecoder().decode(objectType, from: result)
    }
}

func refeshPinnedBar(unpin: String? = nil) {
    var pinnedList = (ud.object(forKey: "pinnedList") ?? []) as! [String]
    if pinnedList.isEmpty { return }
    if let unpin = unpin { pinnedList.removeAll(where: { $0 == unpin }) }
    var allDevices = AirBatteryModel.getAll()
    let ncFiles = getFiles(withExtension: "json", in: ncFolder)
    for ncFile in ncFiles { allDevices += AirBatteryModel.ncGetAll(url: ncFile) }
    let pinnedDevices = allDevices.filter({ pinnedList.contains($0.deviceName) })
    let deviceNames = pinnedDevices.map({ $0.deviceName })
    for device in pinnedDevices {
        if let index = pinnedItems.firstIndex(where: { $0.button?.toolTip == device.deviceName }) {
            pinnedItems[index].button?.title = "\(device.batteryLevel)\(device.isCharging != 0  ? "⚡︎" : "%")"
        } else {
            let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            if let button = statusItem.button {
                let image = deviceStatusBarIcon(device)
                image.isTemplate = true
                button.image = image
                button.title = "\(device.batteryLevel)\(device.isCharging != 0  ? "⚡︎" : "%")"
                button.toolTip = device.deviceName
            }
            pinnedItems.append(statusItem)
        }
    }
    let expItems = pinnedItems.filter({ !pinnedList.contains($0.button?.toolTip ?? "") || !deviceNames.contains($0.button?.toolTip ?? "") })
    let expNames = expItems.map({ $0.button?.toolTip ?? "" })
    DispatchQueue.main.async { for e in expItems { NSStatusBar.system.removeStatusItem(e) } }
    pinnedItems.removeAll{ expNames.contains($0.button?.toolTip ?? "") }
}

@discardableResult
func ensureLoginItem(enabled: Bool) -> Bool {
    let helperBundleIdentifier = "com.wm1634208243.OpenAirBatteryHelper"
    if #available(macOS 13.0, *) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            NSLog("[OpenAirBattery] SMAppService register/unregister failed: \(error.localizedDescription)")
            return false
        }
    } else {
        let ok = SMLoginItemSetEnabled(helperBundleIdentifier as CFString, enabled)
        if !ok { NSLog("[OpenAirBattery] SMLoginItemSetEnabled failed for \(helperBundleIdentifier)") }
        return ok
    }
}

func registerDefaults() {
    UserDefaults.standard.register(defaults: ["LaunchAtLogin": false])
}
