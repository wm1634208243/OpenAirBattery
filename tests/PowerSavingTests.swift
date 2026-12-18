// Exercise production pause/resume coordination with hardware scanners replaced by counters.
extension String { var local: String { self } }

final class Scanner {
    static let shared = Scanner()
    var pauses = 0
    var resumes = 0
    var wakeReads = 0
    enum Trigger { case wake }
    func pauseScanning() { pauses += 1 }
    func resumeScanning(menuIsOpen: Bool = false) { resumes += 1 }
    func pause() { pauses += 1 }
    func resume() { resumes += 1 }
    func run(_ trigger: Trigger) { wakeReads += 1 }
}
typealias InternalBatteryMonitor = Scanner
typealias LogReader = Scanner

final class ExternalPowerMonitor {
    static let shared = ExternalPowerMonitor()
    var isOnBattery = false
}

final class Nearcast {
    var stops = 0
    var resumes = 0
    func stop() { stops += 1 }
    func resume() { resumes += 1 }
}

final class Button { var toolTip: String? }
final class StatusItem { let button: Button? = Button() }

let preferencesName = "OpenAirBattery.tests.\(UUID().uuidString)"
let ud = UserDefaults(suiteName: preferencesName)!
defer { ud.removePersistentDomain(forName: preferencesName) }
let bleBattery = Scanner()
let btdBattery = Scanner()
let netcastService = Nearcast()
let statusBarItem: StatusItem? = StatusItem()
var liveBatteryTimer: DispatchSourceTimer?
var bluetoothSnapshotTimer: DispatchSourceTimer?
var iDeviceScanTimer: DispatchSourceTimer?
var pendingHIDWakeScan: DispatchWorkItem?
var isScreenLocked = false
var isDisplayAsleep = false
var isMenuPopoverOpen = false
var isBackgroundWorkPaused: Bool { BatteryCollectionState.shared.isPaused }
var cancellations = 0
var bluetoothRestarts = 0
var iDeviceRestarts = 0
var snapshotRefreshes = 0
func cancelCollectionProcesses() { cancellations += 1 }
func updateBluetoothFeaturePolling() { bluetoothRestarts += 1 }
func configureIDeviceScanTimer(scanImmediately: Bool = false) { iDeviceRestarts += 1 }
func refreshBluetoothSnapshot() { snapshotRefreshes += 1 }
let macID = "TestMac"
var internalBatteryReads = 0
func getPowerState() -> iBattery {
    internalBatteryReads += 1
    return iBattery(hasBattery: true, isCharging: false, isCharged: false,
                    acPowered: false, timeLeft: "", batteryLevel: 80)
}

var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
    checks += 1
    print("PASS \(message)")
}

func timer() -> DispatchSourceTimer {
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .distantFuture)
    timer.resume()
    return timer
}

ud.register(defaults: ["extremePowerSaving": false, "nearCast": false])
ExternalPowerMonitor.shared.isOnBattery = true
updateBackgroundPollingState()
check(!isBackgroundWorkPaused, "default settings allow battery-powered collection")
liveBatteryTimer = timer()
bluetoothSnapshotTimer = timer()
iDeviceScanTimer = timer()
ud.set(true, forKey: "extremePowerSaving")
updateBackgroundPollingState()
check(isBackgroundWorkPaused && BackgroundWorkStatus.shared.pausedOnBattery,
      "enabling extreme power saving on battery immediately pauses collection")
check(liveBatteryTimer == nil && bluetoothSnapshotTimer == nil && iDeviceScanTimer == nil,
      "battery pause removes every collection timer")
check(bleBattery.pauses == 1 && btdBattery.pauses == 1 && InternalBatteryMonitor.shared.pauses == 1,
      "battery pause reaches BLE, HID and internal-battery collectors")
check(cancellations == 1 && netcastService.stops == 1,
      "battery pause cancels collection subprocesses and Nearcast")
check(statusBarItem?.button?.toolTip == "On battery power — collection paused",
      "menu-bar tooltip explains battery pause")
updateBackgroundPollingState()
check(cancellations == 1, "repeated battery notifications keep pause idempotent")

isScreenLocked = true
ExternalPowerMonitor.shared.isOnBattery = false
updateBackgroundPollingState()
check(isBackgroundWorkPaused && !BackgroundWorkStatus.shared.pausedOnBattery,
      "connecting power while locked preserves screen-lock suspension")
isScreenLocked = false
isDisplayAsleep = true
updateBackgroundPollingState()
check(isBackgroundWorkPaused, "connecting power with a sleeping display preserves suspension")
isDisplayAsleep = false
ud.set(true, forKey: "nearCast")
ud.set("test-group", forKey: "ncGroupID")
updateBackgroundPollingState()
check(!isBackgroundWorkPaused && !BackgroundWorkStatus.shared.isPaused,
      "external power resumes collection after unlock and display wake")
check(bluetoothRestarts == 1 && iDeviceRestarts == 1 && snapshotRefreshes == 1,
      "resume restarts discovery and refreshes battery data")
check(bleBattery.resumes == 1 && btdBattery.resumes == 1 && InternalBatteryMonitor.shared.resumes == 1,
      "resume reaches every collector")
check(netcastService.resumes == 1, "resume restores enabled Nearcast")
updateBackgroundPollingState()
check(bluetoothRestarts == 1, "repeated external-power notifications avoid duplicate collectors")

ExternalPowerMonitor.shared.isOnBattery = true
updateBackgroundPollingState()
ud.set(false, forKey: "extremePowerSaving")
updateBackgroundPollingState()
check(!isBackgroundWorkPaused, "disabling extreme power saving on battery resumes collection")
check(!ud.bool(forKey: "extremePowerSaving"), "the switch is persisted in preferences")
isScreenLocked = true
updateBackgroundPollingState()
ud.set(true, forKey: "extremePowerSaving")
updateBackgroundPollingState()
ud.set(false, forKey: "extremePowerSaving")
updateBackgroundPollingState()
check(isBackgroundWorkPaused, "disabling the switch cannot bypass screen-lock suspension")
isScreenLocked = false
updateBackgroundPollingState()

// Subscribe to the actual production publisher and verify upstream cancellation.
let subject = PassthroughSubject<Int, Never>()
var subscriptions = 0
var upstreamCancellations = 0
var received: [Int] = []
let monitored = subject.handleEvents(receiveSubscription: { _ in subscriptions += 1 },
                                    receiveCancel: { upstreamCancellations += 1 })
let subscription = activeBackgroundPublisher(monitored).sink { received.append($0) }
subject.send(1)
ud.set(true, forKey: "extremePowerSaving")
updateBackgroundPollingState()
subject.send(2)
check(received == [1] && upstreamCancellations == 1,
      "pause cancels the upstream refresh subscription")
ExternalPowerMonitor.shared.isOnBattery = false
updateBackgroundPollingState()
subject.send(3)
check(received == [1, 3] && subscriptions == 2,
      "external power reconnects refresh subscriptions")
subscription.cancel()

var ticks = 0
let clock = activeBackgroundPublisher(Timer.publish(every: 0.01, on: .main, in: .common).autoconnect())
    .sink { _ in ticks += 1 }
RunLoop.current.run(until: Date().addingTimeInterval(0.08))
check(ticks > 0, "refresh timer runs while collection is active")
ExternalPowerMonitor.shared.isOnBattery = true
updateBackgroundPollingState()
let pausedTicks = ticks
RunLoop.current.run(until: Date().addingTimeInterval(0.08))
check(ticks == pausedTicks, "refresh timer emits no wakeups while paused")
ExternalPowerMonitor.shared.isOnBattery = false
updateBackgroundPollingState()
RunLoop.current.run(until: Date().addingTimeInterval(0.08))
check(ticks > pausedTicks, "refresh timer restarts after power reconnects")
clock.cancel()

let systemMonitor = SystemExternalPowerMonitor.shared
var systemCallbacks = 0
systemMonitor.onChange = { systemCallbacks += 1 }
systemMonitor.start()
let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
let sourceType = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String?
check(systemMonitor.isOnBattery == (sourceType == kIOPSBatteryPowerValue || sourceType == kIOPMUPSPowerKey),
      "real power monitor matches this Mac's current power source")
systemMonitor.refresh()
check(systemCallbacks == 2, "real power monitor reports initial and explicit source reads")
systemMonitor.stop()
check(systemMonitor.onChange == nil, "power monitor releases its callback on shutdown")

BatteryCollectionState.shared.setPaused(true)
check(!InternalBattery.status.hasBattery && internalBatteryReads == 0,
      "battery-powered paused startup avoids lazy internal-battery collection")
BatteryCollectionState.shared.setPaused(false)
InternalBattery.status = getPowerState()
let internalUpdate = InternalBattery.statusUpdatedAt
BatteryCollectionState.shared.setPaused(true)
Thread.sleep(forTimeInterval: 0.02)
check(ib2ab(InternalBattery.status).lastUpdate == internalUpdate,
      "opening cached Mac battery data preserves its real update time")
check(internalBatteryReads == 1, "displaying paused Mac battery data cannot trigger a new reading")
BatteryCollectionState.shared.setPaused(false)
InternalBattery.status = getPowerState()
check(InternalBattery.statusUpdatedAt > internalUpdate, "a fresh Mac battery reading advances its timestamp")

print("\(checks) power-saving lifecycle checks passed")
