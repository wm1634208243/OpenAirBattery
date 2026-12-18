#!/usr/bin/env python3
"""Run battery, collector cancellation and power-saving lifecycle checks without launching the app."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
model = (root / "AirBattery/BatteryInfo/AirBatteryModel.swift").read_text()
types, separator, _ = model.partition("\nclass AirBatteryModel {")
if not separator:
    raise RuntimeError("Could not locate the battery model's Foundation-only types")
tests = (root / "tests/AccessoryBatteryTests.swift").read_text()
supports = (root / "AirBattery/Supports/Supports.swift").read_text()
processes = supports[supports.index("private let collectionProcessLock"):supports.index("\nfunc getMenuBarHeight")]
with tempfile.TemporaryDirectory(prefix="openairbattery-tests-") as directory:
    main = Path(directory) / "main.swift"
    binary = Path(directory) / "BatteryTests"
    main.write_text("import Darwin\n" + types + "\n" + processes + "\n" + tests)
    subprocess.run(["xcrun", "swiftc", str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)

    app = (root / "AirBattery/Supports/AirBatteryApp.swift").read_text()
    status = app[app.index("final class BackgroundWorkStatus"):app.index("private let bluetoothSnapshotLock")]
    lifecycle = app[app.index("func stopBackgroundPolling()"):app.index("\nlet bleBattery = BLEBattery()")]
    power = (root / "AirBattery/BatteryInfo/InternalBattery.swift").read_text()
    external = power[power.index("final class ExternalPowerMonitor"):power.index("extension Notification.Name")]
    external = external.replace("ExternalPowerMonitor", "SystemExternalPowerMonitor")
    internal_status = power[power.index("struct iBattery {"):power.index("\n    var name: String?")] + "\n}\n"
    conversion = supports[supports.index("func ib2ab("):supports.index("\nfunc sliceList")]
    lifecycle_tests = (root / "tests/PowerSavingTests.swift").read_text()
    main.write_text("import Darwin\nimport SwiftUI\nimport Combine\nimport IOKit.ps\nimport notify\n" + types
                    + "\n" + status + "\n" + lifecycle + "\n" + external + "\n" + internal_status
                    + "\n" + conversion + "\n" + lifecycle_tests)
    subprocess.run(["xcrun", "swiftc", str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
