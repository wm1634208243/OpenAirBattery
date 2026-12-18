// Foundation-only regression checks for the types used by the app and widget.
extension String {
    var local: String { self }
}

func plist(_ properties: [String: Any]) -> String {
    let data = try! PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0)
    return String(data: data, encoding: .utf8)!
}

func source(_ name: String, part: String? = nil, level: Int = 100, present: Bool = true,
            category: String = "Headset", groupIdentifier: String? = nil) -> String {
    var fields: [String: Any] = [
        "Type": "Accessory Source", "Name": name, "Accessory Category": category,
        "Current Capacity": level, "Is Present": present, "Product ID": 8219,
        "Is Charging": false, "Is Charged": level == 100
    ]
    fields["Part Identifier"] = part
    fields["Group Identifier"] = groupIdentifier
    return plist(fields)
}

func device(_ name: String, type: String, level: Int = 100) -> Device {
    Device(deviceID: name, deviceType: type, deviceName: name,
           batteryLevel: level, isCharging: 0, lastUpdate: 100)
}

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ description: String) {
    precondition(condition(), description)
    checks += 1
    print("PASS \(description)")
}

let internalBattery = plist(["Type": "InternalBattery", "Name": "InternalBattery-0"])
let parsed = AccessoryPowerSource.parse(internalBattery + source(" Test AirPods ", part: "Left", level: 61))!
check(parsed.count == 1, "internal battery is excluded")
check(parsed[0].name == "Test AirPods", "names are normalized")
check(parsed[0].part == "Left" && parsed[0].level == 61, "left part and exact level are preserved")
check(parsed[0].isPresent && !parsed[0].isCharging && !parsed[0].isCharged, "power state is preserved")
check(parsed[0].isSupportedBatteryAccessory, "present headset components are displayable accessories")
check(AccessoryPowerSource.parse(source("Pods", part: "Right", present: false))![0].isPresent == false,
      "explicit absence is preserved")
check(!AccessoryPowerSource.parse(source("Pods", part: "Right", present: false))![0].isSupportedBatteryAccessory,
      "absent accessory parts are excluded from the display list")
check(AccessoryPowerSource.parse(internalBattery)?.isEmpty == true, "a valid snapshot without accessories is accepted")
check(AccessoryPowerSource.parse("") == nil, "empty output is a failure, not a disconnect")
check(AccessoryPowerSource.parse(source("Pods") + "broken XML") == nil, "truncated output cannot clear a valid snapshot")
check(AccessoryPowerSource.parse(source("Pods", level: 101))?.isEmpty == true, "out-of-range source levels are rejected")
check(AccessoryPowerSource.parse(source("Pods", level: 0))![0].level == 0, "a genuine zero percent level is retained")
let mouseSource = plist(["Type": "Accessory Source", "Name": "Mouse", "Accessory Category": "Mouse", "Current Capacity": 75])
check(AccessoryPowerSource.parse(mouseSource)![0].isSupportedBatteryAccessory, "pmset mouse accessories are displayable")
let keyboardSource = plist(["Type": "Accessory Source", "Name": "Keyboard", "Accessory Category": "Keyboard", "Current Capacity": 100])
check(AccessoryPowerSource.parse(keyboardSource)![0].isSupportedBatteryAccessory, "pmset keyboard accessories are displayable")
let groupedHeadset = AccessoryPowerSource.parse(source("wm的AirPods", part: "Right", category: "Headset",
                                                       groupIdentifier: "airpods-group"))![0]
let reportedCase = AccessoryPowerSource.parse(source("wm的AirPods充电盒", part: "Case", level: 100,
                                                      category: "Audio Battery Case", groupIdentifier: "airpods-group"))![0]
check(reportedCase.isHeadphoneAccessory && reportedCase.isSupportedBatteryAccessory,
      "macOS Audio Battery Case category is recognized as a supported accessory")
check(reportedCase.groupIdentifier == "airpods-group", "case group identifier is parsed")
let groupNames = AccessoryPowerSource.headphoneNamesByGroupIdentifier([groupedHeadset, reportedCase])
check(groupNames[reportedCase.groupIdentifier!] == "wm的AirPods",
      "charging case maps to its headphone name through Group Identifier")
check(BluetoothSnapshotPolling.interval(menuIsOpen: false) == 60,
      "background Bluetooth snapshots use a one-minute interval")
check(BluetoothSnapshotPolling.interval(menuIsOpen: true) == 15,
      "menu-open Bluetooth snapshots use a responsive 15-second interval")
check(LiveBatteryPolling.interval(menuIsOpen: false) == 15,
      "background live-battery reads are throttled to 15 seconds")
check(LiveBatteryPolling.interval(menuIsOpen: true) == 1,
      "menu-open live-battery reads remain responsive at one second")
check(BLEScanPolling.interval(menuIsOpen: false, hasConnectedMouse: false) == 120,
      "background BLE discovery sleeps between two-minute scan windows")
check(BLEScanPolling.interval(menuIsOpen: true, hasConnectedMouse: false) == 30,
      "menu-open BLE discovery uses a 30-second scan interval")
check(BLEScanPolling.interval(menuIsOpen: false, hasConnectedMouse: true) == 15,
      "a connected BLE mouse keeps a faster background refresh")
check(BLEScanPolling.interval(menuIsOpen: true, hasConnectedMouse: true) == 9,
      "a connected BLE mouse refreshes faster while the menu is open")
check(IDeviceScanPolling.shouldScan(lastScan: nil, now: 100), "iDevice scan runs on first request")
check(!IDeviceScanPolling.shouldScan(lastScan: 100, now: 159), "iDevice scans are throttled within one minute")
check(IDeviceScanPolling.shouldScan(lastScan: 100, now: 160), "iDevice scan runs after one minute")
check(PowerSourceRefreshPolicy.trailingRefreshDelay(lastRefresh: 10, now: 10.5) == 1.5,
      "power notifications within the throttle window schedule a trailing refresh")
check(PowerSourceRefreshPolicy.trailingRefreshDelay(lastRefresh: 10, now: 12) == nil,
      "power notifications after the throttle window refresh immediately")
check(PowerSourceRefreshPolicy.fallbackInterval == 60,
      "power source polling retains a one-minute fallback")
check(BackgroundWorkPolicy.shouldPause(isScreenLocked: true, isDisplayAsleep: false),
      "screen lock pauses background battery work")
check(BackgroundWorkPolicy.shouldPause(isScreenLocked: false, isDisplayAsleep: true),
      "display sleep pauses background battery work")
check(!BackgroundWorkPolicy.shouldPause(isScreenLocked: false, isDisplayAsleep: false),
      "background battery work resumes only when unlocked and awake")
check(!BatteryFeaturePolicy.shouldScanBLE(readBTDevice: false, readBLEDevice: false, ideviceOverBLE: false),
      "BLE scanning is disabled when all BLE-backed features are off")
check(BatteryFeaturePolicy.shouldScanBLE(readBTDevice: true, readBLEDevice: false, ideviceOverBLE: false),
      "Bluetooth accessory discovery keeps BLE scanning enabled")
check(BatteryFeaturePolicy.shouldScanBLE(readBTDevice: false, readBLEDevice: true, ideviceOverBLE: false),
      "generic BLE discovery independently enables BLE scanning")
check(BatteryFeaturePolicy.shouldScanBLE(readBTDevice: false, readBLEDevice: false, ideviceOverBLE: true),
      "iDevice BLE discovery independently enables BLE scanning")

let left = device("Test AirPods 🄻", type: "ap_pod_left", level: 61)
let right = device("Test AirPods 🅁", type: "ap_pod_right")
let combined = device("Test AirPods 🄻🅁", type: "ap_pod_all")
let chargingCase = device("Test AirPods (Case)", type: "ap_case")
let mouse = device("Mouse", type: "Mouse", level: 80)
let phone = device("Phone", type: "iPhone", level: 59)
let otherHeadphones = device("Other Pods 🅁", type: "ap_pod_right")
let fallback = [left, right, combined, chargingCase, mouse, phone, otherHeadphones]
check(device("Keyboard ", type: "Keyboard").normalizedName == device("Keyboard", type: "Keyboard").normalizedName,
      "a trailing space cannot create a second keyboard identity")
check(device("Keyboard A", type: "Keyboard").normalizedName != device("KeyboardA", type: "Keyboard").normalizedName,
      "meaningful spaces inside device names are preserved")
check(left.headphoneGroupName == right.headphoneGroupName, "left and right share a group")
check(combined.headphoneGroupName == left.headphoneGroupName, "combined records share the same group")
check(chargingCase.headphoneGroupName == left.headphoneGroupName, "the case shares the same group")

var state = AccessoryHeadphoneState()
check(state.applying(to: fallback, at: 100) == fallback, "devices without an accessory report keep their fallback")
state.update(["Test AirPods": [left]], at: 100)
let single = state.applying(to: fallback, at: 101)
check(single.filter { $0.headphoneGroupName == "Test AirPods" } == [left],
      "an authoritative left-only report removes the cached right, combined record, and case")
check(single.contains(mouse) && single.contains(phone) && single.contains(otherHeadphones),
      "unrelated devices remain available")
check(state.applying(to: fallback, at: 129).contains(left), "a brief read failure keeps the last snapshot")
check(!state.applying(to: fallback, at: 130).contains(left), "an expired snapshot is removed after 30 seconds")
check(!state.applying(to: fallback, at: 130).contains(right), "expiry cannot resurrect the cached right ear")
check(!state.applying(to: fallback, at: 99).contains(left), "clock rollback cannot keep a future-dated snapshot")

state.update(["Test AirPods": [left, right]], at: 140)
check(state.applying(to: fallback, at: 141).contains(right), "the right ear returns when the system reports it")
let fullLeft = device("Test AirPods 🄻", type: "ap_pod_left")
state.update(["Test AirPods": [fullLeft, right]], at: 150)
check(state.applying(to: fallback, at: 151).filter { $0.headphoneGroupName == "Test AirPods" }.count == 2,
      "two reported full earbuds are both shown, without a 100 percent heuristic")
state.update([:], at: 160)
check(!state.applying(to: fallback, at: 161).contains(left), "a successful snapshot removes a disappeared group")
check(!state.applying(to: fallback, at: 161).contains(right), "profiler writes cannot bring a disappeared part back")
state.update(["Test AirPods": []], at: 170)
check(!state.applying(to: fallback, at: 171).contains(left), "an explicitly absent group is hidden")
state.update(["Test AirPods": [left, right]], at: 169)
check(!state.applying(to: fallback, at: 171).contains(right), "an older concurrent snapshot cannot overwrite the latest absence")

// The settings chooser uses the same production selection helpers as scan filtering.
let selectedNames = [" Mouse ", "Offline Device", "Manual Device"]
let choices = DeviceListSelection.entries(devices: [mouse, phone], remembered: [], names: selectedNames)
check(choices.count == 4, "scanned and saved names merge without duplicates")
check(choices.first { $0.id == "Mouse" }?.name == " Mouse ", "an existing stored name is preserved")
check(choices.first { $0.id == "Mouse" }?.device == mouse, "selected devices retain current icon and battery metadata")
check(choices.first { $0.id == "Offline Device" }?.isRecentlySeen == false, "saved offline devices remain selectable")
check(choices.first { $0.id == "Offline Device" }?.device == nil, "a manual name does not invent battery metadata")
let afterDisconnect = DeviceListSelection.entries(devices: [], remembered: [mouse], names: ["Mouse"])
check(afterDisconnect.count == 1 && afterDisconnect[0].device == mouse, "disappeared devices retain metadata during the settings session")
check(!afterDisconnect[0].isRecentlySeen, "remembered battery data is not presented as current")
let unselectedChoices = DeviceListSelection.entries(devices: [], remembered: [mouse], names: [])
check(unselectedChoices.count == 1, "unchecking a disappeared device keeps its row stable during the session")
check(DeviceListSelection.setting(true, name: "Mouse", in: [" Mouse "]) == [" Mouse "], "checking does not duplicate existing whitespace variants")
check(DeviceListSelection.setting(false, name: "Mouse", in: [" Mouse ", "Mouse", "Phone"]) == ["Phone"], "unchecking removes all equivalent stored names")
check(DeviceListSelection.setting(true, name: "  ", in: []) == [], "blank manual input cannot create a selection")
check(DeviceListSelection.setting(true, name: "Phone", in: ["Mouse"]) == ["Mouse", "Phone"], "adding a device preserves existing selections")
check(DeviceListSelection.setting(false, name: "Offline Device", in: selectedNames) == [" Mouse ", "Manual Device"], "offline names can be removed")
check(DeviceListSelection.isBlocked("Mouse", names: selectedNames, allowlist: false), "a checked blocklist device is hidden")
check(!DeviceListSelection.isBlocked("Phone", names: selectedNames, allowlist: false), "an unchecked blocklist device is shown")
check(!DeviceListSelection.isBlocked("Mouse", names: selectedNames, allowlist: true), "a checked allowlist device is allowed")
check(DeviceListSelection.isBlocked("Phone", names: selectedNames, allowlist: true), "an unchecked allowlist device is hidden")
check(DeviceListSelection.isBlocked("Phone", names: [], allowlist: true), "an empty allowlist preserves existing hide-all semantics")
var updatedMouse = mouse
updatedMouse.batteryLevel = 75
updatedMouse.lastUpdate = 110
let updatedChoices = DeviceListSelection.entries(devices: [updatedMouse], remembered: [mouse], names: ["Mouse"])
check(updatedChoices[0].device?.batteryLevel == 75, "new scan metadata replaces remembered levels")
check(DeviceListSelection.entries(devices: [mouse, updatedMouse], remembered: [], names: []).count == 1, "duplicate source names produce one stable checkbox")
check(DeviceListSelection.entries(devices: [phone, mouse], remembered: [], names: []).map(\.id) == ["Mouse", "Phone"], "device choices use stable name ordering")

// All combinations preserve lock/display priority while power saving is toggled.
for locked in [false, true] {
    for asleep in [false, true] {
        for enabled in [false, true] {
            for onBattery in [false, true] {
                check(BackgroundWorkPolicy.shouldPause(isScreenLocked: locked, isDisplayAsleep: asleep,
                                                       extremePowerSaving: enabled, isOnBattery: onBattery)
                        == (locked || asleep || (enabled && onBattery)),
                      "power-saving policy locked=\(locked) asleep=\(asleep) enabled=\(enabled) battery=\(onBattery)")
            }
        }
    }
}

let collectionState = BatteryCollectionState()
let oldToken = collectionState.token!
var accepted = 0
check(collectionState.performIfActive(token: oldToken, { accepted += 1 }), "active collection accepts results")
collectionState.setPaused(true)
let frozenDate = collectionState.snapshotDate
Thread.sleep(forTimeInterval: 0.02)
check(collectionState.isPaused && collectionState.token == nil, "paused collection cannot start tasks")
check(collectionState.snapshotDate == frozenDate, "cached readings retain a stable expiry reference while paused")
check(!collectionState.performIfActive { accepted += 1 }, "paused collection rejects result writes")
collectionState.setPaused(true)
check(collectionState.snapshotDate == frozenDate, "repeated pause preserves the cached snapshot")
collectionState.setPaused(false)
check(!collectionState.performIfActive(token: oldToken, { accepted += 1 }), "resume rejects pre-pause callbacks")
check(collectionState.performIfActive(token: collectionState.token, { accepted += 1 }), "resume accepts a new collection session")
check(accepted == 2, "only current active results are committed")

let sharedCollection = BatteryCollectionState.shared
sharedCollection.setPaused(true)
check(process(path: "/bin/echo", arguments: ["blocked"], collection: true) == nil,
      "paused subprocess collection is blocked at launch")
check(process(path: "/bin/echo", arguments: ["manual"]) == "manual",
      "explicit non-collection commands remain usable while paused")
sharedCollection.setPaused(false)
check(process(path: "/bin/echo", arguments: ["resumed"], collection: true) == "resumed",
      "subprocess collection works after resume")

let processDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: processDirectory, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: processDirectory) }
let childFile = processDirectory.appendingPathComponent("child-pid")
let processFinished = DispatchSemaphore(value: 0)
DispatchQueue.global().async {
    let result = process(path: "/bin/sh", arguments: ["-c", "/bin/sleep 30 & echo $! > \"$1\"; wait", "collection-test", childFile.path],
                         timeout: 5, collection: true)
    precondition(result == nil, "cancelled collection must discard its output")
    processFinished.signal()
}
let childDeadline = Date().addingTimeInterval(3)
while !FileManager.default.fileExists(atPath: childFile.path) && Date() < childDeadline {
    Thread.sleep(forTimeInterval: 0.01)
}
let childPID = pid_t(try String(contentsOf: childFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines))!
sharedCollection.setPaused(true)
cancelCollectionProcesses()
let finishDeadline = Date().addingTimeInterval(3)
var finished = false
while !finished && Date() < finishDeadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.01))
    finished = processFinished.wait(timeout: .now()) == .success
}
check(finished, "pause terminates an active collection process")
let childExitDeadline = Date().addingTimeInterval(2)
while kill(childPID, 0) == 0 && Date() < childExitDeadline { Thread.sleep(forTimeInterval: 0.01) }
check(kill(childPID, 0) == -1 && errno == ESRCH, "pause also terminates the collector's shell child")
sharedCollection.setPaused(false)
check(process(path: "/bin/echo", arguments: ["recovered"], collection: true) == "recovered",
      "cancelled collectors do not prevent future scans")

print("\(checks) regression checks passed")
