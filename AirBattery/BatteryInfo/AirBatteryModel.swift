//
//  AirBatteryModel.swift
//  AirBattery
//
//  Created by apple on 2024/2/9.
//

import Foundation

struct btdDevice: Codable, Equatable {
    let time: Date
    let vid: String
    let pid: String
    let type: String
    let mac: String
    let name: String
    let level: Int
}

struct Device: Hashable, Codable {
    var hasBattery: Bool = true
    var deviceID: String
    var deviceType: String
    var deviceName: String
    var deviceModel: String?
    var batteryLevel: Int
    var isCharging: Int
    var isCharged: Bool = false
    var isPaused: Bool = false
    var acPowered: Bool = false
    var isHidden: Bool = false
    var lowPower: Bool = false
    var parentName: String = ""
    var lastUpdate: Double
    var realUpdate: Double = 0.0

    var normalizedName: String {
        deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // 只用于关联同一副耳机的部件，不改动用于提醒和隐藏设置的设备名称。
    var headphoneGroupName: String? {
        let suffix: String
        switch deviceType {
        case "ap_pod_left": suffix = " 🄻"
        case "ap_pod_right": suffix = " 🅁"
        case "ap_pod_all": suffix = " 🄻🅁"
        case "ap_case": suffix = " (Case)".local
        case "Headphones", "Headset": suffix = ""
        default: return nil
        }
        let name = suffix.isEmpty || !deviceName.hasSuffix(suffix)
            ? deviceName : String(deviceName.dropLast(suffix.count))
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    public func hash(into hasher: inout Hasher) {
        hasher.combine(hasBattery)
        hasher.combine(deviceID)
        hasher.combine(deviceType)
        hasher.combine(deviceName)
        hasher.combine(deviceModel)
        hasher.combine(batteryLevel)
        hasher.combine(isCharging)
        hasher.combine(isCharged)
        hasher.combine(isPaused)
        hasher.combine(acPowered)
        hasher.combine(isHidden)
        hasher.combine(lowPower)
        hasher.combine(lastUpdate)
        hasher.combine(realUpdate)
        hasher.combine(parentName)
    }
}

struct AccessoryPowerSource {
    let name: String
    let identifier: String
    let category: String
    let level: Int
    let part: String?
    let groupIdentifier: String?
    let productID: Int?
    let isPresent: Bool
    let isCharging: Bool
    let isCharged: Bool

    var isSupportedBatteryAccessory: Bool {
        guard isPresent else { return false }
        if ["Mouse", "Keyboard", "Trackpad"].contains(where: { category.localizedCaseInsensitiveContains($0) }) {
            return true
        }
        guard isHeadphoneAccessory else { return false }
        if category.localizedCaseInsensitiveContains("Audio Battery Case") { return true }
        guard let part else { return true }
        return ["left", "right", "case"].contains(part.lowercased())
    }

    var isHeadphoneAccessory: Bool {
        category.localizedCaseInsensitiveContains("Headset")
            || category.localizedCaseInsensitiveContains("Headphones")
            || category.localizedCaseInsensitiveContains("Audio Battery Case")
    }

    static func headphoneNamesByGroupIdentifier(_ sources: [AccessoryPowerSource]) -> [String: String] {
        Dictionary(sources.compactMap { source -> (String, String)? in
            guard source.isPresent, source.isHeadphoneAccessory,
                  !source.category.localizedCaseInsensitiveContains("Audio Battery Case"),
                  let groupIdentifier = source.groupIdentifier else { return nil }
            return (groupIdentifier, source.name)
        }, uniquingKeysWith: { first, _ in first })
    }

    // pmset 输出多个独立 plist。任一文档损坏时保留上次快照，不能把读取失败当成全部离线。
    static func parse(_ output: String) -> [AccessoryPowerSource]? {
        let fragments = output.components(separatedBy: "</plist>")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !fragments.isEmpty else { return nil }
        var sources: [AccessoryPowerSource] = []
        for fragment in fragments {
            guard let data = (fragment + "</plist>").data(using: .utf8),
                  let value = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
                  let source = value as? [String: Any] else { return nil }
            guard source["Type"] as? String == "Accessory Source",
                  let rawName = source["Name"] as? String,
                  let category = source["Accessory Category"] as? String,
                  let level = (source["Current Capacity"] as? NSNumber)?.intValue,
                  (0...100).contains(level) else { continue }
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            sources.append(AccessoryPowerSource(
                name: name,
                identifier: source["Accessory Identifier"] as? String ?? name,
                category: category,
                level: level,
                part: source["Part Identifier"] as? String,
                groupIdentifier: source["Group Identifier"] as? String,
                productID: (source["Product ID"] as? NSNumber)?.intValue,
                isPresent: source["Is Present"] as? Bool ?? true,
                isCharging: source["Is Charging"] as? Bool ?? false,
                isCharged: source["Is Charged"] as? Bool ?? false))
        }
        return sources
    }
}

enum BluetoothSnapshotPolling {
    static let backgroundInterval: TimeInterval = 60
    static let menuInterval: TimeInterval = 15

    static func interval(menuIsOpen: Bool) -> TimeInterval {
        menuIsOpen ? menuInterval : backgroundInterval
    }
}

enum LiveBatteryPolling {
    static let backgroundInterval: TimeInterval = 15
    static let menuInterval: TimeInterval = 1

    static func interval(menuIsOpen: Bool) -> TimeInterval {
        menuIsOpen ? menuInterval : backgroundInterval
    }
}

enum BLEScanPolling {
    static let backgroundInterval: TimeInterval = 120
    static let menuInterval: TimeInterval = 30
    static let connectedMouseBackgroundInterval: TimeInterval = 15
    static let connectedMouseMenuInterval: TimeInterval = 9

    static func interval(menuIsOpen: Bool, hasConnectedMouse: Bool) -> TimeInterval {
        if hasConnectedMouse {
            return menuIsOpen ? connectedMouseMenuInterval : connectedMouseBackgroundInterval
        }
        return menuIsOpen ? menuInterval : backgroundInterval
    }
}

enum IDeviceScanPolling {
    static let minimumInterval: TimeInterval = 60

    static func shouldScan(lastScan: TimeInterval?, now: TimeInterval) -> Bool {
        guard let lastScan else { return true }
        return now - lastScan >= minimumInterval
    }
}

enum PowerSourceRefreshPolicy {
    static let eventThrottle: TimeInterval = 2
    static let fallbackInterval: TimeInterval = 60

    static func trailingRefreshDelay(lastRefresh: TimeInterval, now: TimeInterval) -> TimeInterval? {
        let delay = eventThrottle - max(0, now - lastRefresh)
        return delay > 0 ? delay : nil
    }
}

enum BackgroundWorkPolicy {
    static func shouldPause(isScreenLocked: Bool, isDisplayAsleep: Bool,
                            extremePowerSaving: Bool = false, isOnBattery: Bool = false) -> Bool {
        isScreenLocked || isDisplayAsleep || (extremePowerSaving && isOnBattery)
    }
}

// 采集结果与暂停切换共用锁，暂停前排队的任务在恢复后也不能提交旧结果。
final class BatteryCollectionState {
    static let shared = BatteryCollectionState()
    private let lock = NSRecursiveLock()
    private var pausedAt: Date?
    private var generation: UInt64 = 0

    var isPaused: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pausedAt != nil
    }

    var snapshotDate: Date {
        lock.lock()
        defer { lock.unlock() }
        return pausedAt ?? Date()
    }

    var token: UInt64? {
        lock.lock()
        defer { lock.unlock() }
        return pausedAt == nil ? generation : nil
    }

    func isActive(token: UInt64?) -> Bool {
        token != nil && self.token == token
    }

    func setPaused(_ paused: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard paused != (pausedAt != nil) else { return }
        generation &+= 1
        pausedAt = paused ? Date() : nil
    }

    @discardableResult
    func performIfActive(token: UInt64? = nil, _ work: () -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard pausedAt == nil, token == nil || token == generation else { return false }
        work()
        return true
    }
}

enum BatteryFeaturePolicy {
    static func shouldScanBLE(readBTDevice: Bool, readBLEDevice: Bool, ideviceOverBLE: Bool) -> Bool {
        readBTDevice || readBLEDevice || ideviceOverBLE
    }
}

struct AccessoryHeadphoneState {
    private var managedNames: Set<String> = []
    private var reportedDevices: [Device] = []
    private var observedAt: Double = 0

    mutating func update(_ groups: [String: [Device]], at time: Double) {
        guard time >= observedAt else { return }
        managedNames.formUnion(groups.keys)
        reportedDevices = groups.keys.sorted().flatMap { groups[$0] ?? [] }
        observedAt = time
    }

    func applying(to devices: [Device], at time: Double) -> [Device] {
        // 系统附件电源已经识别过的耳机，不再由 profiler 缓存或 BLE 广播重新加回旧部件。
        let fallback = devices.filter {
            guard let group = $0.headphoneGroupName else { return true }
            return !managedNames.contains(group)
        }
        // 读取失败后最多保留 30 秒，不重新退回仍含旧右耳电量的 profiler 数据。
        let fresh = time >= observedAt && time - observedAt < 30
        return fallback + (fresh ? reportedDevices : [])
    }
}


struct DeviceListEntry: Identifiable {
    let name: String
    let device: Device?
    let isRecentlySeen: Bool

    var id: String { DeviceListSelection.normalized(name) }
}

// 名单沿用设备名称保存，首尾空格不再导致重复选择或漏屏蔽。
enum DeviceListSelection {
    static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func contains(_ name: String, in names: [String]) -> Bool {
        let key = normalized(name)
        return names.contains { normalized($0) == key }
    }

    static func setting(_ selected: Bool, name: String, in names: [String]) -> [String] {
        guard !normalized(name).isEmpty else { return names }
        if !selected { return names.filter { normalized($0) != normalized(name) } }
        return contains(name, in: names) ? names : names + [name]
    }

    static func isBlocked(_ name: String, names: [String], allowlist: Bool) -> Bool {
        let selected = contains(name, in: names)
        return allowlist ? !selected : selected
    }

    static func entries(devices: [Device], remembered: [Device], names: [String]) -> [DeviceListEntry] {
        var metadata: [String: Device] = [:]
        for device in remembered + devices where !device.normalizedName.isEmpty {
            if let previous = metadata[device.normalizedName], previous.lastUpdate > device.lastUpdate { continue }
            metadata[device.normalizedName] = device
        }
        let recentNames = Set(devices.map(\.normalizedName))
        var displayNames = metadata.mapValues(\.deviceName)
        for name in names where !normalized(name).isEmpty {
            // 保留旧名单中的精确名称，不破坏已有提醒或置顶设置。
            displayNames[normalized(name)] = name
        }
        return displayNames.map { key, name in
            DeviceListEntry(name: name, device: metadata[key], isRecentlySeen: recentNames.contains(key))
        }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }
}

class AirBatteryModel {
    private static let lock = NSLock()
    private static var devices: [Device] = []
    private static var accessoryHeadphones = AccessoryHeadphoneState()
    // 多个蓝牙扫描器会在不同线程同时写入设备列表，读写都必须经过 lock，这里只返回快照
    static var Devices: [Device] {
        let time = BatteryCollectionState.shared.snapshotDate.timeIntervalSince1970
        lock.lock()
        defer { lock.unlock() }
        return accessoryHeadphones.applying(to: devices, at: time)
    }
    static let machineType = ud.string(forKey: "machineType") ?? "Mac"
    static let key = "com.wm1634208243.OpenAirBattery.widget"

    static func updateAccessoryHeadphones(_ groups: [String: [Device]], at time: Double) {
        BatteryCollectionState.shared.performIfActive {
            lock.lock()
            defer { lock.unlock() }
            accessoryHeadphones.update(groups, at: time)
        }
    }
    
    static func updateDevice(_ device: Device) {
        BatteryCollectionState.shared.performIfActive {
            //let blockedItems = (ud.object(forKey: "blockedDevices") as? [String]) ?? [String]()
            //if blockedItems.contains(device.deviceName) { return }
            // 电量限制在 0~100，避免蓝牙数据解析异常时出现 125% 之类的数值
            var device = device
            if device.hasBattery { device.batteryLevel = min(100, max(0, device.batteryLevel)) }
            lock.lock()
            defer { lock.unlock() }
            if let index = devices.firstIndex(where: { $0.normalizedName == device.normalizedName }) {
                // 不同数据源可能在名称末尾加空格，保留已有名称以兼容提醒、置顶和隐藏设置。
                device.deviceName = devices[index].deviceName
                devices[index] = device
            } else {
                devices.append(device)
            }
        }
    }
    
    static func hideDevice(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        for index in devices.indices {
            if devices[index].deviceName == name {
                devices[index].isHidden = true
            }
        }
    }
    
    static func unhideDevice(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        for index in devices.indices {
            if devices[index].deviceName == name {
                devices[index].isHidden = false
            }
        }
    }

    static func removeDevice(deviceID: String, deviceName: String) {
        lock.lock()
        defer { lock.unlock() }
        devices.removeAll {
            $0.deviceID.caseInsensitiveCompare(deviceID) == .orderedSame && $0.deviceName == deviceName
        }
    }
    
    static func getBlackList() -> [Device] {
        let blackList = (ud.object(forKey: "blackList") ?? []) as! [String]
        let devices = getAll(noFilter: true)
        return devices.filter({ blackList.contains($0.deviceName) })
    }
    
    static func getAll(reverse: Bool = false, noFilter: Bool = false, includeBlocked: Bool = false) -> [Device] {
        let thisMac = ud.string(forKey: "deviceName")
        let disappearTime = (ud.object(forKey: "disappearTime") ?? 20) as! Int
        let blackList = (ud.object(forKey: "blackList") ?? []) as! [String]
        let now = BatteryCollectionState.shared.snapshotDate.timeIntervalSince1970
        let snapshot = Devices
        var list = (reverse ? Array(snapshot.reversed()) : snapshot).filter {
            if disappearTime == 0 { return now - $0.lastUpdate < 30 }
            if disappearTime == Int(UInt32.max) { return true }
            return now - $0.lastUpdate < Double(disappearTime * 60)
        }
        if !noFilter { list = list.filter { !blackList.contains($0.deviceName) && !$0.isHidden } }
        var newList: [Device] = list.filter({ $0.parentName == thisMac })
        for d in list {
            if d.parentName == "" && d.parentName != thisMac {
                newList.append(d)
                for sd in list.filter({ $0.parentName == d.deviceName }) {
                    newList.append(sd)
                }
            }
        }
        for dd in list.filter({ !newList.contains($0) }) { newList.append(dd) }
        // 设置页需要屏蔽前的扫描结果，其他调用仍沿用原有过滤行为。
        return includeBlocked ? newList : newList.filter({ !checkIfBlocked(name: $0.deviceName) })
    }
    
    static func getByName(_ name: String) -> Device? {
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        for d in getAll(noFilter: true) { if d.normalizedName == normalizedName { return d } }
        return nil
    }
    
    static func getByID(_ id: String) -> Device? {
        for d in getAll(noFilter: true) { if d.deviceID == id { return d } }
        return nil
    }
    
    static func singleDeviceName() -> String {
        var url: URL
        let bundleIdentifier = Bundle.main.bundleIdentifier
        if bundleIdentifier == key {
            url = fd.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("singleDeviceName")
            let devicename = try? String(contentsOf: url, encoding: .utf8)
            return devicename ?? ""
        } else {
            url = fd.urls(for: .libraryDirectory, in: .userDomainMask).first!.appendingPathComponent("Containers/\(key)/Data/Documents/singleDeviceName")
            try? ud.string(forKey: "deviceOnWidget")?.write(to: url, atomically: true, encoding: .utf8)
        }
        return ""
    }
    
    static func getJsonURL() -> URL {
        var url: URL
        let bundleIdentifier = Bundle.main.bundleIdentifier
        if bundleIdentifier == key {
            url = fd.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("data.json")
        } else {
            url = fd.urls(for: .libraryDirectory, in: .userDomainMask).first!.appendingPathComponent("Containers/\(key)/Data/Documents/data.json")
        }
        return url
    }
    
    static func writeData(){
        BatteryCollectionState.shared.performIfActive {
            //let showMac = ud.object(forKey: "showMacOnWidget") as? Bool ?? true
            let revList = ud.object(forKey: "revListOnWidget") as? Bool ?? false
        
            var devices = getAll(reverse: revList)
            let ibStatus = InternalBattery.status
            if ibStatus.hasBattery && showThisMacInList { devices.insert(ib2ab(ibStatus), at: 0) }
            do {
                let jsonData = try JSONEncoder().encode(devices)
                try jsonData.write(to: getJsonURL())
            } catch {
                print("Write JSON error：\(error)")
            }
        }
    }
    
    static func readData(url: URL = getJsonURL()) -> [Device]{
        do {
            let jsonData = try Data(contentsOf: url)
            let list = try JSONDecoder().decode([Device].self, from: jsonData)
            return list
        } catch {
            print("Read JSON error：\(error)")
        }
        return []
    }
    
    static func ncGetAll(url: URL, fromWidget: Bool = false) -> [Device] {
        let disappearTime = (ud.object(forKey: "disappearTime") ?? 20) as! Int
        let devices = readData(url: url)
        let now = Double(Date().timeIntervalSince1970)
        var localDevices = getAll().map({ $0.deviceName })
        if fromWidget { localDevices = readData().map({ $0.deviceName }) }
        var list = devices.filter {
            if disappearTime == 0 { return now - $0.lastUpdate < 30 }
            if disappearTime == Int(UInt32.max) { return true }
            return now - $0.lastUpdate < Double(disappearTime * 60)
        }
            .filter({!localDevices.contains($0.deviceName)})
        if let first = devices.first { if !list.contains(first) && list.count != 0 { list.insert(first, at: 0) }}
        if let first = list.first { if list.count == 1 && !first.hasBattery { return [] }}
        return list
    }
    
    static func checkIfBlocked(name: String) -> Bool {
        let whitelistMode = ud.bool(forKey: "whitelistMode")
        let blockedItems = (ud.object(forKey: "blockedDevices") as? [String]) ?? [String]()
        return DeviceListSelection.isBlocked(name, names: blockedItems, allowlist: whitelistMode)
    }
}
