//
//  GlassStyle.swift
//  AirBattery
//
//  macOS 26 的系统玻璃外观，旧系统保持原有样式
//

import SwiftUI

extension View {
    /// 悬停高亮：macOS 26 及以上显示为系统玻璃胶囊，旧系统使用 legacy 指定的半透明背景
    @ViewBuilder func hoverGlass(_ active: Bool, legacy: Color = .clear) -> some View {
        if #available(macOS 26.0, *) {
            // 未悬停时不加任何背景；Glass.clear 仍会画出一层可见的圆面
            if active {
                self.padding(3).glassEffect(.regular.interactive(), in: .capsule)
            } else {
                self.padding(3)
            }
        } else {
            self.background(active ? legacy : .clear, in: Capsule())
        }
    }

    /// 相邻的玻璃元素需要放在同一个容器里，系统才能让它们正确地互相折射
    @ViewBuilder func glassContainer(spacing: CGFloat) -> some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
    }
}
