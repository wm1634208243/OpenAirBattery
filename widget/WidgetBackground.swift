//
//  WidgetBackground.swift
//  widget
//
//  小组件背景交由系统绘制
//

import SwiftUI

extension View {
    /// macOS 26 及以上由系统为小组件绘制玻璃背景，旧系统保持原样
    @ViewBuilder func widgetSystemBackground() -> some View {
        if #available(macOS 26.0, *) {
            self.containerBackground(for: .widget) { Color.clear }
        } else {
            self
        }
    }
}
