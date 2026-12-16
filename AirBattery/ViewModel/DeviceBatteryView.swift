import SwiftUI

enum DeviceBatteryGeometry {
    static let bodyWidth: CGFloat = 18.5
    static let bodyHeight: CGFloat = 9.5
    static let interiorWidth: CGFloat = 14
    static let drawingWidth: CGFloat = 20.5
    static let width: CGFloat = 24
    static let height: CGFloat = 10

    static func fillWidth(for level: Int) -> CGFloat {
        interiorWidth * CGFloat(min(max(level, 0), 100)) / 100
    }
}

struct DeviceBatteryView: View {
    var item: Device
    var foregroundColor: Color = .primary

    // 图形右侧保留符号边距，避免系统符号与自绘电池的布局宽度不一致。
    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(foregroundColor.opacity(0.38), lineWidth: 1)
                .frame(width: DeviceBatteryGeometry.bodyWidth, height: DeviceBatteryGeometry.bodyHeight)
            BatteryTerminal()
                .fill(foregroundColor.opacity(0.38))
                .frame(width: 1.5, height: 4)
                .offset(x: DeviceBatteryGeometry.bodyWidth + 0.5)
            ZStack {
                batteryFill
                if item.isCharging != 0 {
                    chargingBolt.foregroundColor(.black).blendMode(.destinationOut)
                }
            }
            .compositingGroup()
            if item.isCharging != 0 {
                // 实心区域镂空，空白区域使用前景色，任意电量下闪电都保持完整。
                chargingBolt
                    .foregroundColor(foregroundColor)
                    .mask {
                        ZStack {
                            Rectangle()
                            batteryFill.blendMode(.destinationOut)
                        }
                        .compositingGroup()
                    }
            }
        }
        .frame(width: DeviceBatteryGeometry.width, height: DeviceBatteryGeometry.height, alignment: .leading)
        .accessibilityLabel(Text("\(item.batteryLevel)%"))
    }

    private var batteryFill: some View {
        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(foregroundColor)
            .frame(width: DeviceBatteryGeometry.fillWidth(for: item.batteryLevel), height: 5.5)
            .offset(x: 2)
            .frame(width: DeviceBatteryGeometry.bodyWidth, height: DeviceBatteryGeometry.bodyHeight, alignment: .leading)
    }

    private var chargingBolt: some View {
        Image(systemName: "bolt.fill")
            .font(.system(size: 7, weight: .semibold))
            .frame(width: DeviceBatteryGeometry.bodyWidth, height: DeviceBatteryGeometry.bodyHeight)
    }
}

private struct BatteryTerminal: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addCurve(to: CGPoint(x: rect.minX, y: rect.maxY),
                      control1: CGPoint(x: rect.minX + rect.width * 4 / 3, y: rect.minY),
                      control2: CGPoint(x: rect.minX + rect.width * 4 / 3, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
