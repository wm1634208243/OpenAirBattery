var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ description: String) {
    precondition(condition(), description)
    checks += 1
    print("PASS \(description)")
}

func sample(_ name: String, type: String, level: Int, charging: Bool = false, model: String? = nil) -> Device {
    Device(deviceID: name, deviceType: type, deviceName: name, deviceModel: model,
           batteryLevel: level, isCharging: charging ? 1 : 0, lastUpdate: Date().timeIntervalSince1970)
}

let samples = [
    sample("wm的MacBook Pro", type: "macbookpro", level: 80),
    sample("wm的AirPods 🄻", type: "ap_pod_left", level: 61, model: "Airpods 4"),
    sample("AULA-F75 5.0 KB", type: "Keyboard", level: 100),
    sample("ATK A9 ULTRA MAX 2.0", type: "Mouse", level: 75),
    sample("名字很长的 iPhone 用于检查文字截断与百分比对齐", type: "iPhone", level: 59),
    sample("AirPods Pro (Case)", type: "ap_case", level: 30, charging: true, model: "Airpods Pro 2")
]
check(DeviceBatteryGeometry.fillWidth(for: -1) == 0, "negative levels cannot draw outside the battery")
check(DeviceBatteryGeometry.fillWidth(for: 0) == 0, "zero percent has no residual fill")
check(DeviceBatteryGeometry.fillWidth(for: 100) == DeviceBatteryGeometry.interiorWidth, "full charge occupies the exact battery interior")
check(DeviceBatteryGeometry.fillWidth(for: 125) == DeviceBatteryGeometry.interiorWidth, "over-range levels cannot overflow")
check(DeviceBatteryGeometry.fillWidth(for: 1) > 0, "one percent retains a fractional fill")
check(DeviceBatteryGeometry.fillWidth(for: 75) < DeviceBatteryGeometry.fillWidth(for: 80), "fill follows the precise percentage")
check(2 + DeviceBatteryGeometry.interiorWidth <= DeviceBatteryGeometry.bodyWidth - 2, "the fill stays inside both outline insets")
check(DeviceBatteryGeometry.bodyWidth + 0.5 + 1.5 == DeviceBatteryGeometry.drawingWidth, "the battery terminal fits the reported layout width")
check(DeviceRowStyle.rowHeight >= 26, "device symbols fit the shared row height")
for count in [6, 8] {
    let height = DeviceRowStyle.widgetRowHeight(availableHeight: 312, deviceCount: count)
    let total = height * CGFloat(count)
    check(abs(total - 312) < 0.01, "\(count) widget rows with overlay separators fit the available height")
}
check(DeviceRowStyle.widgetSlotCount(deviceCount: 1) == 6, "sparse widgets retain six system-style slots")
check(DeviceRowStyle.widgetSlotCount(deviceCount: 8) == 8, "eight devices receive eight slots")
check(DeviceRowStyle.widgetSlotCount(deviceCount: 12) == 8, "the existing eight-device limit is preserved")
check(DeviceRowStyle.horizontalInset + DeviceRowStyle.iconColumnWidth + DeviceRowStyle.columnSpacing == 50,
      "device names begin at the reference 50-point column")
check(344 - DeviceRowStyle.trailingInset - DeviceBatteryGeometry.width
      - DeviceRowStyle.batterySpacing - DeviceRowStyle.percentageWidth == 269,
      "percentages begin at the reference 269-point column")
check(DeviceRowStyle.symbolSize(for: "iphone") == nil, "uncalibrated symbols preserve their native aspect ratio")
check(deviceSymbolName(samples[0]) == "macbook", "modern MacBooks retain their notched system symbol")
for sample in samples.prefix(4) {
    check(deviceSymbolName(sample) != nil, "\(sample.deviceType) resolves to a system device symbol")
}

struct RowFixture: View {
    let devices: [Device]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(devices.indices, id: \.self) { index in
                DeviceRowView(item: devices[index]) { DeviceBatteryStatusView(item: devices[index]) }
                if index < devices.count - 1 { DeviceRowSeparator() }
            }
        }
        .padding(.vertical, 8)
    }
}

struct BatteryFixture: View {
    var body: some View {
        VStack(spacing: 18) {
            ForEach([false, true], id: \.self) { charging in
                HStack(spacing: 15) {
                    ForEach([0, 1, 10, 30, 75, 100], id: \.self) { level in
                        VStack(spacing: 8) {
                            DeviceBatteryView(item: sample("Battery", type: "Mouse", level: level, charging: charging))
                            Text("\(level)%").font(.system(size: 10).monospacedDigit())
                        }
                    }
                }
            }
        }
        .padding(18)
    }
}

@available(macOS 13.0, *)
@MainActor func render<V: View>(_ view: V, name: String, width: CGFloat, height: CGFloat, scheme: ColorScheme) {
    let canvas = view
        .frame(width: width, height: height)
        .background(scheme == .dark ? Color(red: 0.13, green: 0.13, blue: 0.14) : Color.white)
        .environment(\.colorScheme, scheme)
        .environment(\.displayScale, 2)
    let renderer = ImageRenderer(content: canvas)
    renderer.scale = 2
    guard let image = renderer.cgImage,
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        preconditionFailure("Could not render \(name)")
    }
    check(image.width == Int(width * 2) && image.height == Int(height * 2), "\(name) renders at the requested 2x dimensions")
    let output = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + "@2x.png")
    try! png.write(to: output)
}

@available(macOS 13.0, *)
@MainActor func batteryPixels(level: Int, charging: Bool, scheme: ColorScheme) -> Data {
    let glyph = DeviceBatteryView(item: sample("Battery", type: "Mouse", level: level, charging: charging))
        .frame(width: 32, height: 18)
        .background(scheme == .dark ? Color.black : Color.white)
        .environment(\.colorScheme, scheme)
        .environment(\.displayScale, 2)
    let renderer = ImageRenderer(content: glyph)
    renderer.scale = 2
    guard let bytes = renderer.cgImage?.dataProvider?.data else {
        preconditionFailure("Could not render the battery glyph")
    }
    return bytes as Data
}

if #available(macOS 13.0, *) {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        let percentage = NSAttributedString(string: "100%", attributes: [
            .font: NSFont.systemFont(ofSize: DeviceRowStyle.percentagePointSize, weight: .regular)
        ])
        check(percentage.size().width <= DeviceRowStyle.percentageWidth, "100 percent fits in one line")
        for scheme in [ColorScheme.light, .dark] {
            let appearance = scheme == .dark ? "dark" : "light"
            let height = DeviceRowStyle.rowHeight * CGFloat(samples.count)
                + DeviceRowStyle.separatorHeight * CGFloat(samples.count - 1) + 16
            render(RowFixture(devices: samples), name: "device-rows-\(appearance)", width: 328, height: height, scheme: scheme)
            for level in [0, 1, 10, 30, 75, 100] {
                let idle = batteryPixels(level: level, charging: false, scheme: scheme)
                let charging = batteryPixels(level: level, charging: true, scheme: scheme)
                check(idle != charging, "charging bolt stays visible at \(level) percent in \(appearance) mode")
            }
            let referenceDevices = [samples[0],
                sample("wm的AirPods 🄻", type: "ap_pod_left", level: 62, model: "Airpods 4"),
                samples[2], sample("ATK A9 ULTRA MAX 2.0", type: "Mouse", level: 80)]
            let reference = SimpleEntry(date: Date(), data: referenceDevices, family: .systemLarge, mainApp: true, deviceName: "")
            render(LargeWidgetView(entry: reference), name: "large-widget-reference-\(appearance)", width: 344, height: 344, scheme: scheme)
            let entry = SimpleEntry(date: Date(), data: samples, family: .systemLarge, mainApp: true, deviceName: "")
            render(LargeWidgetView(entry: entry), name: "large-widget-\(appearance)", width: 344, height: 344, scheme: scheme)
            let crowded = SimpleEntry(date: Date(), data: samples + [samples[0], samples[1]], family: .systemLarge, mainApp: true, deviceName: "")
            render(LargeWidgetView(entry: crowded), name: "large-widget-eight-\(appearance)", width: 344, height: 344, scheme: scheme)
            render(BatteryFixture(), name: "battery-levels-\(appearance)", width: 300, height: 132, scheme: scheme)
        }
    }
}
print("\(checks) presentation checks passed")
