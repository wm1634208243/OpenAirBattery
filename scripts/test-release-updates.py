#!/usr/bin/env python3
"""Compile the real release checker and run it against scripted HTTP responses."""
from pathlib import Path
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory(prefix="openairbattery-update-") as directory:
    binary = Path(directory) / "ReleaseUpdateTests"
    subprocess.run([
        "xcrun", "swiftc",
        str(root / "AirBattery/Supports/ReleaseUpdateChecker.swift"),
        str(root / "tests/ReleaseUpdateTests.swift"),
        "-o", str(binary),
    ], check=True)
    subprocess.run([str(binary), *sys.argv[1:]], check=True)
