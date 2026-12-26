import SwiftUI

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
}

/// CFNew 配色（与 Android CFNew 优选 Material 3 Expressive 备用色板 / Aurora 调色板对齐）
enum CFNewTheme {

    static func primary(_ dark: Bool) -> Color { dark ? Color(hex: 0x4FD8E0) : Color(hex: 0x00696E) }
    static func onBackground(_ dark: Bool) -> Color { dark ? Color(hex: 0xE0E3E3) : Color(hex: 0x191C1C) }
    static func onSurfaceVariant(_ dark: Bool) -> Color { dark ? Color(hex: 0xBEC8C9) : Color(hex: 0x3F4849) }
    static func surfaceContainerHigh(_ dark: Bool) -> Color { dark ? Color(hex: 0x252B2C) : Color(hex: 0xE7EBEB) }
    static func errorColor(_ dark: Bool) -> Color { dark ? Color(hex: 0xFFB4AB) : Color(hex: 0xBA1A1A) }
    static func errorContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x93000A) : Color(hex: 0xFFDAD6) }
    static func onErrorContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0xFFDAD6) : Color(hex: 0x410002) }
    static func primaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x004F53) : Color(hex: 0x7CF6FD) }
    static func onPrimaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x7CF6FD) : Color(hex: 0x002022) }
    static func tertiaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x523885) : Color(hex: 0xEBDCFF) }
    static func onTertiaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0xEBDCFF) : Color(hex: 0x260E56) }
    static func secondaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0x324B4D) : Color(hex: 0xCCE8EA) }
    static func onSecondaryContainer(_ dark: Bool) -> Color { dark ? Color(hex: 0xCCE8EA) : Color(hex: 0x051F21) }

    static func success(_ dark: Bool) -> Color { dark ? Color(hex: 0x7EDB9A) : Color(hex: 0x1E8E4E) }
    static func warning(_ dark: Bool) -> Color { dark ? Color(hex: 0xFFC06B) : Color(hex: 0xB26A00) }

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
        case 3: return dark ? Color(hex: 0x34D399) : Color(hex: 0x059669)
        case 2: return dark ? Color(hex: 0x2DD4BF) : Color(hex: 0x0D9488)
        case 1: return dark ? Color(hex: 0xFBBF24) : Color(hex: 0xD97706)
        default: return onSurfaceVariant(dark).opacity(0.42)
        }
    }

    static func glassTint(_ dark: Bool) -> Color {
        dark ? Color(hex: 0x0A111C, alpha: 0.52) : Color.white.opacity(0.56)
    }

    static func chipBackground(_ dark: Bool) -> Color {
        dark ? Color.black.opacity(0.22) : Color.white.opacity(0.55)
    }
}
