#!/usr/bin/env python3
"""Compile the shared production views and render light/dark test fixtures on macOS."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
model = (root / 'AirBattery/BatteryInfo/AirBatteryModel.swift').read_text().partition('\nclass AirBatteryModel {')[0]
supports = (root / 'AirBattery/Supports/Supports.swift').read_text()
icons = supports[supports.index('let deviceSymbolNames:'):supports.index('\nlet appleMacPrefix')]
widget = (root / 'widget/BatteryWidget.swift').read_text()
entry = widget[widget.index('struct SimpleEntry:'):widget.index('\nstruct batteryWidgetEntryView')]
large = widget[widget.index('struct LargeWidgetView:'):widget.index('\nstruct SmallWidgetView')]
# Only the hardware identity and timeline provider are replaced in this standalone harness.
# Device types, symbol resolution, row layout, battery drawing and large widget are production code.
fixtures = '''
import AppKit
import SwiftUI
import WidgetKit
extension String { var local: String { self } }
let macID = ""
let macBookList: [String: String] = [:]
let macProList: [String: String] = [:]
enum ViewSizeTimelineProvider { typealias Entry = SimpleEntry }
'''
views = '\n'.join((root / file).read_text() for file in [
    'AirBattery/ViewModel/DeviceBatteryView.swift',
    'AirBattery/ViewModel/DeviceRowView.swift',
])
checks = (root / 'tests/DevicePresentationTests.swift').read_text()
output = root / 'build/ui-refinement/snapshots'
output.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix='openairbattery-presentation-') as directory:
    main = Path(directory) / 'main.swift'
    binary = Path(directory) / 'PresentationTests'
    main.write_text(fixtures + model + icons + entry + views + large + checks)
    subprocess.run(['xcrun', 'swiftc', str(main), '-o', str(binary)], check=True)
    subprocess.run([str(binary), str(output)], check=True)
