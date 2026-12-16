#!/usr/bin/env python3
"""Run the actual Foundation-only battery types without launching the app."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
model = (root / "AirBattery/BatteryInfo/AirBatteryModel.swift").read_text()
types, separator, _ = model.partition("\nclass AirBatteryModel {")
if not separator:
    raise RuntimeError("Could not locate the battery model's Foundation-only types")
tests = (root / "tests/AccessoryBatteryTests.swift").read_text()
with tempfile.TemporaryDirectory(prefix="openairbattery-tests-") as directory:
    main = Path(directory) / "main.swift"
    binary = Path(directory) / "BatteryTests"
    main.write_text(types + "\n" + tests)
    subprocess.run(["xcrun", "swiftc", str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
