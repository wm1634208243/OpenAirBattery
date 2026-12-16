import SwiftUI

enum DeviceRowStyle {
    static let rowHeight: CGFloat = 44
    static let horizontalInset: CGFloat = 15
    static let trailingInset: CGFloat = 16
    static let iconColumnWidth: CGFloat = 20
    static let columnSpacing: CGFloat = 15
    static let percentageWidth: CGFloat = 28
    static let batterySpacing: CGFloat = 7
    static let separatorHeight: CGFloat = 0.5
    static let namePointSize: CGFloat = 11
    static let percentagePointSize: CGFloat = 10
    static let nameFont: Font = .system(size: namePointSize, weight: .regular)
    static let percentageFont: Font = .system(size: percentagePointSize, weight: .regular)

    // Optical bounds measured from a 344-point system Batteries widget at 2×.
    static func symbolSize(for symbol: String) -> CGSize? {
        switch symbol {
        case "keyboard.fill": return CGSize(width: 20, height: 13)
        case "macbook", "macbook.gen2": return CGSize(width: 20, height: 11.5)
        case "computermouse.fill": return CGSize(width: 10, height: 16)
        case "airpods.gen4.left", "airpods.gen4.right": return CGSize(width: 10, height: 16)
        default: return nil
        }
    }

    static func symbolVerticalOffset(for type: String) -> CGFloat {
        ["Keyboard", "ap_pod_left", "ap_pod_right"].contains(type) ? 0.5 : 0
    }

    static func widgetSlotCount(deviceCount: Int) -> Int {
        max(6, min(8, deviceCount))
    }

    static func widgetRowHeight(availableHeight: CGFloat, deviceCount: Int) -> CGFloat {
        availableHeight / CGFloat(widgetSlotCount(deviceCount: deviceCount))
    }
}

struct DeviceRowIcon: View {
    let item: Device

    var body: some View {
        Group {
            if let symbol = deviceSymbolName(item) {
                if let size = DeviceRowStyle.symbolSize(for: symbol) {
                    Image(systemName: symbol)
                        .resizable()
                        .symbolRenderingMode(.monochrome)
                        .frame(width: size.width, height: size.height)
                        .offset(y: DeviceRowStyle.symbolVerticalOffset(for: item.deviceType))
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .regular))
                        .symbolRenderingMode(.monochrome)
                }
            } else {
                deviceIconImage(item)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 22)
            }
        }
        .frame(width: DeviceRowStyle.iconColumnWidth, height: 26)
        .foregroundColor(.primary)
        .accessibilityHidden(true)
    }
}

struct DeviceBatteryStatusView: View {
    let item: Device

    var body: some View {
        if item.hasBattery {
            HStack(spacing: DeviceRowStyle.batterySpacing) {
                Text("\(item.batteryLevel)%")
                    .font(DeviceRowStyle.percentageFont)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(width: DeviceRowStyle.percentageWidth, alignment: .leading)
                DeviceBatteryView(item: item)
                    .accessibilityHidden(true)
            }
            .foregroundColor(.primary)
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}

struct DeviceRowView<Trailing: View>: View {
    let item: Device
    var hasAlert = false
    var isPinned = false
    var height: CGFloat = DeviceRowStyle.rowHeight
    var inset: CGFloat = DeviceRowStyle.horizontalInset
    var trailingInset: CGFloat = DeviceRowStyle.trailingInset
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: DeviceRowStyle.columnSpacing) {
            DeviceRowIcon(item: item)
            HStack(spacing: 4) {
                DeviceNameLabel(item: item)
                    .font(DeviceRowStyle.nameFont)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                if hasAlert {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                }
                if isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.leading, inset)
        .padding(.trailing, trailingInset)
        .frame(height: height)
        .contentShape(Rectangle())
    }
}

struct DeviceRowSeparator: View {
    var inset: CGFloat = DeviceRowStyle.horizontalInset
    var trailingInset: CGFloat = DeviceRowStyle.trailingInset

    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.18))
            .frame(height: DeviceRowStyle.separatorHeight)
            .padding(.leading, inset + DeviceRowStyle.iconColumnWidth + DeviceRowStyle.columnSpacing)
            .padding(.trailing, trailingInset)
            .accessibilityHidden(true)
    }
}

// Keep the name in a single text run so CJK/Latin spacing matches ordinary system labels.
struct DeviceNameLabel: View {
    let item: Device

    private var isStale: Bool {
        Date().timeIntervalSince1970 - item.lastUpdate > 600
    }

    var body: some View {
        HStack(spacing: 2) {
            let name = item.headphoneGroupName ?? item.deviceName
            let isSingleEarbud = ["ap_pod_left", "ap_pod_right"].contains(item.deviceType)
            Text((isStale ? "⚠︎ " : "") + (isSingleEarbud ? name : item.deviceName))
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            if isSingleEarbud {
                Image(systemName: item.deviceType == "ap_pod_left" ? "l.circle.fill" : "r.circle.fill")
                    .font(.system(size: 9, weight: .regular))
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text((isStale ? "⚠︎ " : "") + item.deviceName))
    }
}
