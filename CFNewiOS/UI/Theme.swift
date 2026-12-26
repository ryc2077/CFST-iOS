import SwiftUI
import UIKit

// MARK: - 颜色工具

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    /// 动态颜色：同一表达式跟随系统浅色 / 深色模式自动切换。
    /// 用于拿不到 `\.colorScheme` 的 View extension（毛玻璃背景层等）。
    static func adaptive(light: UInt32, lightAlpha: CGFloat = 1, dark: UInt32, darkAlpha: CGFloat = 1) -> Color {
        Color(UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(cfHex: dark, alpha: darkAlpha)
                : UIColor(cfHex: light, alpha: lightAlpha)
        })
    }
}

private extension UIColor {
    convenience init(cfHex hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}

/// CFNew 配色（与 Android CFNew 优选 Material 3 Expressive 备用色板 / Aurora 调色板对齐）
/// 所有文字 / 图标色都是自适应的：浅色模式深墨海军蓝，深色模式亮白，保证 WCAG AA（≥ 4.5:1）。
enum CFNewTheme {

    // MARK: - 语义强调色（浅色加深，深色提亮）

    static func primary(_ dark: Bool) -> Color { dark ? Color(hex: 0x4FD8E0) : Color(hex: 0x00696E) }
    static func errorColor(_ dark: Bool) -> Color { dark ? Color(hex: 0xFFB4AB) : Color(hex: 0xBA1A1A) }
    static func errorContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x93000A) : Color(hex: 0xFFDAD6) }
    static func onErrorContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0xFFDAD6) : Color(hex: 0x410002) }
    static func primaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x004F53) : Color(hex: 0x7CF6FD) }
    static func onPrimaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x7CF6FD) : Color(hex: 0x002022) }
    static func tertiaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x523885) : Color(hex: 0xEBDCFF) }
    static func onTertiaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0xEBDCFF) : Color(hex: 0x260E56) }
    static func secondaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x324B4D) : Color(hex: 0xCCE8EA) }
    static func onSecondaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0xCCE8EA) : Color(hex: 0x051F21) }

    static func success(_ dark: Bool) -> Color { dark ? Color(hex: 0x7EDB9A) : Color(hex: 0x15803D) }
    static func warning(_ dark: Bool) -> Color { dark ? Color(hex: 0xFFC06B) : Color(hex: 0x9A5B00) }

    // MARK: - 自适应文字 / 图标色

    /// 主要文字：浅色深墨海军蓝 #141C30（对白 ≈ 15:1），深色 #F5F7FF
    static func textPrimary(_ dark: Bool) -> Color { dark ? Color(hex: 0xF5F7FF) : Color(hex: 0x141C30) }
    /// 次要文字：浅色石板海军蓝 #3D4A6B（对白 ≈ 7.8:1），深色 #C2CBE0
    static func textSecondary(_ dark: Bool) -> Color { dark ? Color(hex: 0xC2CBE0) : Color(hex: 0x3D4A6B) }
    /// 三级 / 提示文字：浅色 #5C698A（对白 ≈ 4.9:1，只放在卡片上），深色 #8E9BB8
    static func textTertiary(_ dark: Bool) -> Color { dark ? Color(hex: 0x8E9BB8) : Color(hex: 0x5C698A) }

    static func onBackground(_ dark: Bool) -> Color { textPrimary(dark) }
    static func onSurfaceVariant(_ dark: Bool) -> Color { textSecondary(dark) }
    static func surfaceContainerHigh(_ dark: Bool) -> Color { dark ? Color(hex: 0x252B2C) : Color(hex: 0xE7EBEB) }

    // MARK: - 表面 / 描边 / 分隔线

    /// 卡片内的输入框底色
    static func fieldFill(_ dark: Bool) -> Color { dark ? Color.black.opacity(0.26) : Color.white.opacity(0.72) }
    /// 输入框 / 分隔描边
    static func fieldStroke(_ dark: Bool) -> Color { dark ? Color.white.opacity(0.18) : Color(hex: 0x141C30, alpha: 0.18) }
    static func divider(_ dark: Bool) -> Color { dark ? Color.white.opacity(0.14) : Color(hex: 0x141C30, alpha: 0.14) }
    /// 环形仪表未填充轨道
    static func ringTrack(_ dark: Bool) -> Color { dark ? Color.white.opacity(0.14) : Color(hex: 0x141C30, alpha: 0.12) }

    // MARK: - 强调元素

    /// 主操作按钮（拉取节点 / 一键连接 / 一键使用）：白字在实心蓝上 ≥ 4.9:1
    static func accentBlue(_ dark: Bool) -> Color { dark ? Color(hex: 0x0B7FC0) : Color(hex: 0x0875B5) }
    /// 断开 / 取消 / 太慢了（白字 ≥ 4.7:1）
    static func accentRose(_ dark: Bool) -> Color { dark ? Color(hex: 0xE11D48) : Color(hex: 0xBE123C) }
    /// 收藏星标（浅色用深琥珀保证可见）
    static func favorite(_ dark: Bool) -> Color { dark ? Color(hex: 0xFFC107) : Color(hex: 0xB45309) }
    /// 候选池名次 / 当前使用高亮
    static func rankAccent(_ dark: Bool) -> Color { dark ? Color(hex: 0x67E8F9) : Color(hex: 0x0369A1) }

    static func latencyAccent(_ ms: Double, dark: Bool) -> Color {
        if ms < 120 { return success(dark) }
        if ms < 220 { return warning(dark) }
        return errorColor(dark)
    }

    static func speedAccent(_ speedMBps: Double, dark: Bool) -> Color {
        if speedMBps >= 10 { return success(dark) }
        if speedMBps >= 3 { return primary(dark) }
        return onSurfaceVariant(dark)
    }

    /// 综合分档位：0=0速(置灰) · 1=1..39(琥珀) · 2=40..59(青) · 3=≥60(翠绿)
    static func scoreTier(score: Int, dead: Bool) -> Int {
        if dead || score <= 0 { return 0 }
        if score >= 60 { return 3 }
        if score >= 40 { return 2 }
        return 1
    }

    static func scoreTierColor(score: Int, dead: Bool, dark: Bool) -> Color {
        switch scoreTier(score: score, dead: dead) {
        case 3: return dark ? Color(hex: 0x34D399) : Color(hex: 0x047857)
        case 2: return dark ? Color(hex: 0x2DD4BF) : Color(hex: 0x0F766E)
        case 1: return dark ? Color(hex: 0xFBBF24) : Color(hex: 0xB45309)
        default: return textTertiary(dark)
        }
    }

    static func glassTint(_ dark: Bool) -> Color {
        dark ? Color(white: 0.12).opacity(0.58) : Color.white.opacity(0.72)
    }

    /// 玻璃芯片 / 状态胶囊底色
    static func chipBackground(_ dark: Bool) -> Color {
        dark ? Color.black.opacity(0.22) : Color.white.opacity(0.66)
    }

    /// 分段标签未选中胶囊底色
    static func tabUnselected(_ dark: Bool) -> Color {
        dark ? Color.white.opacity(0.10) : Color(hex: 0x141C30, alpha: 0.06)
    }
}
