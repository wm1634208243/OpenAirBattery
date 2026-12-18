//
//  MagicBattery.swift
//  AirBattery
//
//  Created by apple on 2024/2/9.
//
import SwiftUI
import Foundation
import IOBluetooth
import Combine

class SPBluetoothDataModel {
    static var shared: SPBluetoothDataModel = SPBluetoothDataModel()
    private let lock = NSLock()
    private let refreshQueue = DispatchQueue(label: "OpenAirBattery.system-bluetooth-refresh", qos: .utility)
    private var storedData: String = "{}"
    private var refreshPending = false
    // system_profiler 的结果会被后台定时器刷新，读取方在其它线程，读写都经过 lock
    var data: String {
        get { lock.lock(); defer { lock.unlock() }; return storedData }
        set { lock.lock(); storedData = newValue; lock.unlock() }
    }
    
    func refeshData(completion: @escaping (String) -> Void, error: (() -> Void)? = nil) {
        guard let token = BatteryCollectionState.shared.token else { error?(); return }
        lock.lock()
        if refreshPending {
            let snapshot = storedData
            lock.unlock()
            if snapshot != "{}" {
                if !BatteryCollectionState.shared.performIfActive(token: token, { completion(snapshot) }) { error?() }
            } else { error?() }
            return
        }
        refreshPending = true
        lock.unlock()

        refreshQueue.async {
            defer {
                self.lock.lock()
                self.refreshPending = false
                self.lock.unlock()
            }
            guard BatteryCollectionState.shared.isActive(token: token) else { error?(); return }
            if let result = process(path: "/usr/sbin/system_profiler", arguments: ["SPBluetoothDataType", "-json"], collection: true) {
                if !BatteryCollectionState.shared.performIfActive(token: token, {
                    self.data = result
                    completion(result)
                }) { error?() }
            } else {
                error?()
            }
        }
    }
}

class MagicBattery {
    static var shared: MagicBattery = MagicBattery()
    
    //var scanTimer: Timer?
    @AppStorage("readBTDevice") var readBTDevice = true
    //@AppStorage("readBTHID") var readBTHID = true
    @AppStorage("updateInterval") var updateInterval = 1
    @AppStorage("deviceName") var deviceName = "Mac"
    
    func startScan() {
        //let interval = TimeInterval(59.0 * updateInterval)
        //scanTimer = Timer.scheduledTimer(timeInterval: interval, target: self, selector: #selector(scanDevices), userInfo: nil, repeats: true)
        print("ℹ️ Start scanning Magic devices...")
        scanDevices()
    }
    
    @objc func scanDevices() {
        guard !isBackgroundWorkPaused else { return }
        //Thread.detachNewThread {
            if self.readBTDevice {
                self.getIOBTBattery()
                self.getOtherBTBattery()
                self.getMagicBattery()
                self.getOldMagicKeyboard()
                self.getOldMagicTrackpad()
                self.getOldMagicMouse()
            }
        //}
    }
    
    // 快速路径：从系统蓝牙守护进程和 IORegistry 读取，耗时几毫秒，由每秒定时器调用
    func readLiveBatteries() {
        guard readBTDevice, !isBackgroundWorkPaused else { return }
        getIOBTBattery()
        getMagicBattery()
        getOldMagicKeyboard()
        getOldMagicTrackpad()
        getOldMagicMouse()
    }

    func isConnectedBLEMouse(_ name: String) -> Bool {
        guard readBTDevice,
              let json = try? JSONSerialization.jsonObject(with: Data(SPBluetoothDataModel.shared.data.utf8)) as? [String: Any],
              let sections = json["SPBluetoothDataType"] as? [[String: Any]],
              let connected = sections.first?["device_connected"] as? [[String: Any]] else { return false }

        return connected.contains { device in
            guard let deviceName = device.keys.first,
                  deviceName == name,
                  let info = device[deviceName] as? [String: Any],
                  (info["device_minorType"] as? String)?.localizedCaseInsensitiveContains("Mouse") == true,
                  let services = info["device_services"] as? String else { return false }
            return services.localizedCaseInsensitiveContains("HID BLE")
        }
    }
    
    func findParentKey(forValue value: Any, in json: [String: Any]) -> String? {
        for (key, subJson) in json {
            if let subJsonDictionary = subJson as? [String: Any] {
                if subJsonDictionary.values.contains(where: { $0 as? String == value as? String }) {
                    return key
                } else if let parentKey = findParentKey(forValue: value, in: subJsonDictionary) {
                    return parentKey
                }
            } else if let subJsonArray = subJson as? [[String: Any]] {
                for subJsonDictionary in subJsonArray {
                    if subJsonDictionary.values.contains(where: { $0 as? String == value as? String }) {
                        return key
                    } else if let parentKey = findParentKey(forValue: value, in: subJsonDictionary) {
                        return parentKey
                    }
                }
            }
        }
        return nil
    }
    
    func getDeviceName(_ mac: String, _ def: String) -> String {
        //guard let result = process(path: "/usr/sbin/system_profiler", arguments: ["SPBluetoothDataType", "-json"], collection: true) else { return def }
        if let json = try? JSONSerialization.jsonObject(with: Data(SPBluetoothDataModel.shared.data.utf8), options: []) as? [String: Any] {
            if let parent = findParentKey(forValue: mac, in: json) {
                return parent
            }
        }
        return def
    }
    
    func getDeviceType(_ mac: String, _ def: String) -> String {
        if let json = try? JSONSerialization.jsonObject(with: Data(SPBluetoothDataModel.shared.data.utf8), options: []) as? [String: Any],
           let SPBluetoothDataTypeRaw = json["SPBluetoothDataType"] as? [Any],
           let SPBluetoothDataType = SPBluetoothDataTypeRaw[0] as? [String: Any]{
            if let device_connected = SPBluetoothDataType["device_connected"] as? [Any]{
                for device in device_connected{
                    let d = device as! [String: Any]
                    if let n = d.keys.first, let info = d[n] as? [String: Any] {
                        if let id = info["device_address"] as? String,
                           let type = info["device_minorType"] as? String{
                            if id == mac { return type }
                        }
                    }
                }
            }
        }
        return def
    }
    
    func getDeviceTypeWithPID(_ pid: String, _ def: String) -> String {
        if let json = try? JSONSerialization.jsonObject(with: Data(SPBluetoothDataModel.shared.data.utf8), options: []) as? [String: Any],
           let SPBluetoothDataTypeRaw = json["SPBluetoothDataType"] as? [Any],
           let SPBluetoothDataType = SPBluetoothDataTypeRaw[0] as? [String: Any]{
            if let device_connected = SPBluetoothDataType["device_connected"] as? [Any]{
                for device in device_connected{
                    let d = device as! [String: Any]
                    if let n = d.keys.first, let info = d[n] as? [String: Any] {
                        if let id = info["device_productID"] as? String,
                           let type = info["device_minorType"] as? String{
                            if id == pid { return type }
                        }
                    }
                }
            }
        }
        return def
    }
    
    func readMagicBattery(object: io_object_t) {
        var mac = ""
        var type = "hid"
        var status = 0
        var percent = 0
        var productName = ""
        let lastUpdate = Date().timeIntervalSince1970
        if let productProperty = IORegistryEntryCreateCFProperty(object, "DeviceAddress" as CFString, kCFAllocatorDefault, 0) {
            mac = productProperty.takeRetainedValue() as! String
            mac = mac.replacingOccurrences(of:"-", with:":").uppercased()
        }
        if let percentProperty = IORegistryEntryCreateCFProperty(object, "BatteryStatusFlags" as CFString, kCFAllocatorDefault, 0) {
            status = percentProperty.takeRetainedValue() as! Int
            if status == 4 { status = 0 }
        }
        if let percentProperty = IORegistryEntryCreateCFProperty(object, "BatteryPercent" as CFString, kCFAllocatorDefault, 0) {
            percent = percentProperty.takeRetainedValue() as! Int
        }
        if let productProperty = IORegistryEntryCreateCFProperty(object, "Product" as CFString, kCFAllocatorDefault, 0) {
            productName = productProperty.takeRetainedValue() as! String
            if productName.contains("Trackpad") { type = "Trackpad" }
            if productName.contains("Keyboard") { type = "Keyboard" }
            if productName.contains("Mouse") { type = "MMouse" }
            if type == "hid" {
                type = getDeviceType(mac, type)
                if type.contains("Trackpad") { type = "Trackpad" }
                if type.contains("Keyboard") { type = "Keyboard" }
                if type.contains("Mouse") { type = "MMouse" }
            } else {
                productName = getDeviceName(mac, productName)
            }
        }
        if !productName.contains("Internal"){
            AirBatteryModel.updateDevice(Device(deviceID: mac, deviceType: type, deviceName: productName, batteryLevel: percent, isCharging: status, parentName: deviceName, lastUpdate: lastUpdate))
        }
    }

    func getMagicBattery() {
        guard !isBackgroundWorkPaused else { return }
        var serialPortIterator = io_iterator_t()
        var object : io_object_t
        let masterPort: mach_port_t
        if #available(macOS 12.0, *) {
            masterPort = kIOMainPortDefault // New name in macOS 12 and higher
        } else {
            masterPort = kIOMasterPortDefault // Old name in macOS 11 and lower
        }
        let matchingDict : CFDictionary = IOServiceMatching("AppleDeviceManagementHIDEventService")
        let kernResult = IOServiceGetMatchingServices(masterPort, matchingDict, &serialPortIterator)
        
        if KERN_SUCCESS == kernResult {
            repeat {
                object = IOIteratorNext(serialPortIterator)
                if object != 0 { readMagicBattery(object: object) }
            } while object != 0
            IOObjectRelease(object)
        }
        IOObjectRelease(serialPortIterator)
    }
    
    func getOldMagicKeyboard() {
        guard !isBackgroundWorkPaused else { return }
        var serialPortIterator = io_iterator_t()
        var object : io_object_t
        let masterPort: mach_port_t
        if #available(macOS 12.0, *) { masterPort = kIOMainPortDefault } else { masterPort = kIOMasterPortDefault }
        let matchingDict : CFDictionary = IOServiceMatching("AppleBluetoothHIDKeyboard")
        let kernResult = IOServiceGetMatchingServices(masterPort, matchingDict, &serialPortIterator)
        if KERN_SUCCESS == kernResult {
            repeat {
                object = IOIteratorNext(serialPortIterator)
                if object != 0 { readMagicBattery(object: object) }
            } while object != 0
            IOObjectRelease(object)
        }
        IOObjectRelease(serialPortIterator)
    }
    
    func getOldMagicTrackpad() {
        guard !isBackgroundWorkPaused else { return }
        var serialPortIterator = io_iterator_t()
        var object : io_object_t
        let masterPort: mach_port_t
        if #available(macOS 12.0, *) { masterPort = kIOMainPortDefault } else { masterPort = kIOMasterPortDefault }
        let matchingDict : CFDictionary = IOServiceMatching("BNBTrackpadDevice")
        let kernResult = IOServiceGetMatchingServices(masterPort, matchingDict, &serialPortIterator)
        if KERN_SUCCESS == kernResult {
            repeat {
                object = IOIteratorNext(serialPortIterator)
                if object != 0 { readMagicBattery(object: object) }
            } while object != 0
            IOObjectRelease(object)
        }
        IOObjectRelease(serialPortIterator)
    }
    
    func getOldMagicMouse() {
        guard !isBackgroundWorkPaused else { return }
        var serialPortIterator = io_iterator_t()
        var object : io_object_t
        let masterPort: mach_port_t
        if #available(macOS 12.0, *) { masterPort = kIOMainPortDefault } else { masterPort = kIOMasterPortDefault }
        let matchingDict : CFDictionary = IOServiceMatching("BNBMouseDevice")
        let kernResult = IOServiceGetMatchingServices(masterPort, matchingDict, &serialPortIterator)
        if KERN_SUCCESS == kernResult {
            repeat {
                object = IOIteratorNext(serialPortIterator)
                if object != 0 { readMagicBattery(object: object) }
            } while object != 0
            IOObjectRelease(object)
        }
        IOObjectRelease(serialPortIterator)
    }
    
    func getAirpods() {
        guard !isBackgroundWorkPaused else { return }
        let now = Date().timeIntervalSince1970
        //guard let result = process(path: "/usr/sbin/system_profiler", arguments: ["SPBluetoothDataType", "-json"], collection: true) else { return }
        if let json = try? JSONSerialization.jsonObject(with: Data(SPBluetoothDataModel.shared.data.utf8), options: []) as? [String: Any],
        let SPBluetoothDataTypeRaw = json["SPBluetoothDataType"] as? [Any],
        let SPBluetoothDataType = SPBluetoothDataTypeRaw[0] as? [String: Any]{
            if let device_connected = SPBluetoothDataType["device_connected"] as? [Any]{
                for device in device_connected{
                    let d = device as! [String: Any]
                    if let n = d.keys.first, let info = d[n] as? [String: Any] {
                        var productID = "200e"
                        var mainDevice: Device?
                        var subDevices: [Device] = []
                        if let level = info["device_batteryLevelCase"] as? String {
                            var id = n
                            if let mac = info["device_address"] as? String { id = mac }
                            if let pid = info["device_productID"] as? String { productID = pid.replacingOccurrences(of: "0x", with: "") }
                            if let level = Int(level.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "%", with: "")) {
                                if var apCase = AirBatteryModel.getByName(n + " (Case)".local) {
                                    apCase.batteryLevel = level
                                    apCase.lastUpdate = now
                                    mainDevice = apCase
                                } else {
                                    mainDevice = Device(deviceID: id, deviceType: "ap_case", deviceName: n + " (Case)".local, deviceModel: getHeadphoneModel(productID.lowercased()), batteryLevel: level, isCharging: 0, lastUpdate: now)
                                }
                            }
                        }
                        if let level = info["device_batteryLevelLeft"] as? String {
                            var id = n
                            if let mac = info["device_address"] as? String { id = mac }
                            if let pid = info["device_productID"] as? String { productID = pid.replacingOccurrences(of: "0x", with: "") }
                            if let level = Int(level.replacingOccurrences(of: "%", with: "")) {
                                if var apLeft = AirBatteryModel.getByName(n + " 🄻") {
                                    apLeft.batteryLevel = level
                                    apLeft.lastUpdate = now
                                    apLeft.isHidden = false
                                    subDevices.append(apLeft)
                                } else {
                                    subDevices.append(Device(deviceID: id, deviceType: "ap_pod_left", deviceName: n + " 🄻", deviceModel: getHeadphoneModel(productID.lowercased()), batteryLevel: level, isCharging: 0, parentName: n + " (Case)".local, lastUpdate: now))
                                }
                            }
                            mainDevice?.deviceModel = getHeadphoneModel(productID)
                        }
                        if let level = info["device_batteryLevelRight"] as? String {
                            var id = n
                            if let mac = info["device_address"] as? String { id = mac }
                            if let pid = info["device_productID"] as? String { productID = pid.replacingOccurrences(of: "0x", with: "") }
                            if let level = Int(level.replacingOccurrences(of: "%", with: "")) {
                                if var apRight = AirBatteryModel.getByName(n + " 🅁") {
                                    apRight.batteryLevel = level
                                    apRight.lastUpdate = now
                                    apRight.isHidden = false
                                    subDevices.append(apRight)
                                } else {
                                    subDevices.append(Device(deviceID: id, deviceType: "ap_pod_right", deviceName: n + " 🅁", deviceModel: getHeadphoneModel(productID.lowercased()), batteryLevel: level, isCharging: 0, parentName: n + " (Case)".local, lastUpdate: now))
                                }
                            }
                            mainDevice?.deviceModel = getHeadphoneModel(productID)
                        }
                        if let apCase = mainDevice { AirBatteryModel.updateDevice(apCase) }
                        if subDevices.count != 0 {
                            if subDevices.count == 2 {
                                if abs(Int(subDevices[0].batteryLevel) - Int(subDevices[1].batteryLevel)) < 3 {
                                    AirBatteryModel.hideDevice(n + " 🄻")
                                    AirBatteryModel.hideDevice(n + " 🅁")
                                    AirBatteryModel.updateDevice(Device(deviceID: n + "_All", deviceType: "ap_pod_all", deviceName: n + " 🄻🅁", deviceModel: getHeadphoneModel(productID.lowercased()), batteryLevel: Int(min(subDevices[0].batteryLevel, subDevices[1].batteryLevel)), isCharging: 0, parentName: n + " (Case)".local, lastUpdate: now))
                                } else {
                                    AirBatteryModel.hideDevice(n + " 🄻🅁")
                                    for pod in subDevices { AirBatteryModel.updateDevice(pod) }
                                }
                            } else {
                                AirBatteryModel.hideDevice(n + " 🄻🅁")
                                for pod in subDevices { AirBatteryModel.updateDevice(pod) }
                            }
                        }
                    }
                }
            }
        }
    }
    
    func getOtherBTBattery(readAccessories: Bool = true) {
        guard !isBackgroundWorkPaused else { return }
        if readAccessories { getAccessoryPowerSources() }

        guard let json = try? JSONSerialization.jsonObject(with: Data(SPBluetoothDataModel.shared.data.utf8)) as? [String: Any],
              let sections = json["SPBluetoothDataType"] as? [[String: Any]],
              let connected = sections.first?["device_connected"] as? [[String: Any]] else { return }

        for device in connected {
            guard let name = device.keys.first,
                  let info = device[name] as? [String: Any],
                  (info["device_vendorID"] as? String) != "0x004C",
                  let address = info["device_address"] as? String,
                  let type = info["device_minorType"] as? String,
                  let level = batteryPercent(in: info) else { continue }

            AirBatteryModel.updateDevice(Device(deviceID: address.replacingOccurrences(of: "-", with: ":").uppercased(),
                                                 deviceType: type,
                                                 deviceName: name,
                                                 batteryLevel: level,
                                                 isCharging: 0,
                                                 lastUpdate: Date().timeIntervalSince1970))
        }
    }

    func getAccessoryPowerSources() {
        guard readBTDevice, !isBackgroundWorkPaused else { return }
        guard let output = process(path: "/usr/bin/pmset", arguments: ["-g", "accps", "-xml"], timeout: 5, collection: true) else {
            print("⚠️ Accessory power snapshot unavailable: pmset returned no output")
            return
        }
        guard let sources = AccessoryPowerSource.parse(output) else {
            print("⚠️ Accessory power snapshot could not be parsed")
            return
        }
        let pairedDevices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        let now = Date().timeIntervalSince1970
        var headphoneGroups: [String: [Device]] = [:]
        let headphoneNamesByGroupID = AccessoryPowerSource.headphoneNamesByGroupIdentifier(sources)

        for source in sources {
            let name = source.name
            let category = source.category

            let pairedAddress = pairedDevices.first(where: {
                $0.name?.trimmingCharacters(in: .whitespacesAndNewlines) == name
            })?.addressString
            let deviceID = pairedAddress?.replacingOccurrences(of: "-", with: ":").uppercased()
                ?? source.identifier

            if source.isHeadphoneAccessory {
                let type: String
                let suffix: String
                let part = category.localizedCaseInsensitiveContains("Audio Battery Case")
                    ? "case" : source.part?.lowercased()
                switch part {
                case "left": (type, suffix) = ("ap_pod_left", " 🄻")
                case "right": (type, suffix) = ("ap_pod_right", " 🅁")
                case "case": (type, suffix) = ("ap_case", " (Case)".local)
                case nil: (type, suffix) = ("Headphones", "")
                default: continue
                }
                let groupName = part == "case"
                    ? source.groupIdentifier.flatMap { headphoneNamesByGroupID[$0] } ?? name
                    : name
                if headphoneGroups[groupName] == nil { headphoneGroups[groupName] = [] }
                guard source.isPresent else { continue }
                let model = source.productID.map { getHeadphoneModel(String($0, radix: 16)) }
                headphoneGroups[groupName, default: []].append(Device(
                    deviceID: source.identifier,
                    deviceType: type,
                    deviceName: groupName + suffix,
                    deviceModel: model,
                    batteryLevel: source.level,
                    isCharging: source.isCharging ? 1 : 0,
                    isCharged: source.isCharged,
                    parentName: suffix.isEmpty ? "" : groupName + " (Case)".local,
                    lastUpdate: now))
                continue
            }

            guard source.isPresent,
                  ["Mouse", "Keyboard", "Trackpad"].contains(where: { category.localizedCaseInsensitiveContains($0) }) else { continue }
            var device = AirBatteryModel.getByName(name) ?? Device(deviceID: deviceID,
                                                                    deviceType: category,
                                                                    deviceName: name,
                                                                    batteryLevel: source.level,
                                                                    isCharging: 0,
                                                                    lastUpdate: now)
            device.deviceID = deviceID
            device.deviceType = category
            device.batteryLevel = source.level
            device.isCharging = source.isCharging ? 1 : 0
            device.isCharged = source.isCharged
            device.lastUpdate = now
            AirBatteryModel.updateDevice(device)
        }
        AirBatteryModel.updateAccessoryHeadphones(headphoneGroups, at: now)
        print("ℹ️ Accessory power snapshot: \(sources.filter(\.isSupportedBatteryAccessory).count) supported sources, \(AirBatteryModel.Devices.count) battery devices")
    }

    private func batteryPercent(in info: [String: Any]) -> Int? {
        for key in ["device_batteryLevelMain", "device_batteryLevel", "batteryPercentSingle"] {
            guard let raw = info[key] else { continue }
            let value: Int?
            if let text = raw as? String {
                let normalized = text.replacingOccurrences(of: "%", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                value = Int(normalized)
            } else if let number = raw as? NSNumber {
                value = number.intValue
            } else {
                value = nil
            }
            if let value, (0...100).contains(value) { return value }
        }
        return nil
    }
    
    func getIOBTBattery() {
        guard !isBackgroundWorkPaused else { return }
        if let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for device in devices {
                let name = device.name
                let address = device.addressString
                let connected = device.isConnected()
                //let usb = device.getValue(forKey: "isPluggedOverUSB") as! Bool ?? false
                
                if connected && !device.isAppleDevice {
                    if let battery = device.getValue(forKey: "batteryPercentSingle") as? Int, let name = name, let address = address, battery != 0 {
                        let type = getDeviceType(address.replacingOccurrences(of: "-", with: ":").uppercased(),"")
                        AirBatteryModel.updateDevice(Device(deviceID: address, deviceType: type, deviceName: name, batteryLevel: battery, isCharging: 0, lastUpdate: Date().timeIntervalSince1970))
                    }
                    //let left = device.getValue(forKey: "batteryPercentLeft") as? Int
                    //let right = device.getValue(forKey: "batteryPercentRight") as? Int
                    //let _case = device.getValue(forKey: "batteryPercentCase") as? Int
                }
            }
        }
    }
}

extension IOBluetoothDevice {
    func getValue(forKey: String) -> Any? {
        if self.responds(to: Selector((forKey))) {
            return self.value(forKey: forKey)
        }
        return nil
    }
    
    var isAppleDevice: Bool {
        return self.getValue(forKey: "isAppleDevice") as? Bool ?? false
    }
}
