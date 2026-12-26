import SwiftUI

/// 极光氛围（跟随 VPN 状态）：断开=冷灰蓝/靛蓝，优选=电光紫+青，已连接=翡翠/青绿，连接保持=暖琥珀/金，错误=珊瑚玫瑰
enum AuroraMood {
    case idle, busy, connected, keep, error
}

struct AuroraPalette {
    let backgroundTop: Color
    let backgroundBottom: Color
    let blobA: Color
    let blobB: Color
    let blobC: Color
    let blobD: Color
    /// 强调色：Hero 呼吸光晕 / 发光描边 / 波形曲线使用
    let accent: Color
    let dark: Bool
}

/// 纯函数：状态 → 极光氛围
func auroraMood(for status: VpnStatus, keepConnection: Bool, hasError: Bool) -> AuroraMood {
    if status == .connected && keepConnection { return .keep }
    if status == .connected { return .connected }
    if status == .optimizing || status == .connecting { return .busy }
    if hasError { return .error }
    return .idle
}

/// 纯函数：氛围 → 极光配色（与 Android CFNew 优选 v1.0.13 完全一致）
func auroraPalette(for mood: AuroraMood, dark: Bool) -> AuroraPalette {
    if dark {
        switch mood {
        case .idle:
            return AuroraPalette(backgroundTop: Color(hex: 0x070B18), backgroundBottom: Color(hex: 0x0E1428),
                                 blobA: Color(hex: 0x3B5BFF), blobB: Color(hex: 0x6D4AFF), blobC: Color(hex: 0x2563EB), blobD: Color(hex: 0x4338CA),
                                 accent: Color(hex: 0x8EA2FF), dark: true)
        case .busy:
            return AuroraPalette(backgroundTop: Color(hex: 0x0A0820), backgroundBottom: Color(hex: 0x160E33),
                                 blobA: Color(hex: 0x8B5CF6), blobB: Color(hex: 0x22D3EE), blobC: Color(hex: 0xA855F7), blobD: Color(hex: 0x4F46E5),
                                 accent: Color(hex: 0xA78BFA), dark: true)
        case .connected:
            return AuroraPalette(backgroundTop: Color(hex: 0x03130F), backgroundBottom: Color(hex: 0x062A22),
                                 blobA: Color(hex: 0x10B981), blobB: Color(hex: 0x14B8A6), blobC: Color(hex: 0x2DD4BF), blobD: Color(hex: 0x0D9488),
                                 accent: Color(hex: 0x34D399), dark: true)
        case .keep:
            return AuroraPalette(backgroundTop: Color(hex: 0x160F04), backgroundBottom: Color(hex: 0x2A1C08),
                                 blobA: Color(hex: 0xF59E0B), blobB: Color(hex: 0xFBBF24), blobC: Color(hex: 0xFB923C), blobD: Color(hex: 0xB45309),
                                 accent: Color(hex: 0xFBBF24), dark: true)
        case .error:
            return AuroraPalette(backgroundTop: Color(hex: 0x190A0F), backgroundBottom: Color(hex: 0x2A1018),
                                 blobA: Color(hex: 0xFB7185), blobB: Color(hex: 0xF43F5E), blobC: Color(hex: 0xFDA4AF), blobD: Color(hex: 0xF97316),
                                 accent: Color(hex: 0xFB7185), dark: true)
        }
    }
    switch mood {
    case .idle:
        return AuroraPalette(backgroundTop: Color(hex: 0xEDF2FF), backgroundBottom: Color(hex: 0xE2E9FF),
                             blobA: Color(hex: 0xA5B4FC), blobB: Color(hex: 0xC4B5FD), blobC: Color(hex: 0x93C5FD), blobD: Color(hex: 0xBFD7FE),
                             accent: Color(hex: 0x4F46E5), dark: false)
    case .busy:
        return AuroraPalette(backgroundTop: Color(hex: 0xF2EDFF), backgroundBottom: Color(hex: 0xE9E4FF),
                             blobA: Color(hex: 0xC4B5FD), blobB: Color(hex: 0xA5F3FC), blobC: Color(hex: 0xD8B4FE), blobD: Color(hex: 0xA5B4FC),
                             accent: Color(hex: 0x7C3AED), dark: false)
    case .connected:
        return AuroraPalette(backgroundTop: Color(hex: 0xE9FAF3), backgroundBottom: Color(hex: 0xDCF5EB),
                             blobA: Color(hex: 0x6EE7B7), blobB: Color(hex: 0x5EEAD4), blobC: Color(hex: 0xA7F3D0), blobD: Color(hex: 0x67E8F9),
                             accent: Color(hex: 0x059669), dark: false)
    case .keep:
        return AuroraPalette(backgroundTop: Color(hex: 0xFFF7E6), backgroundBottom: Color(hex: 0xFFEFD2),
                             blobA: Color(hex: 0xFCD34D), blobB: Color(hex: 0xFDE68A), blobC: Color(hex: 0xFDBA74), blobD: Color(hex: 0xFEF08A),
                             accent: Color(hex: 0xD97706), dark: false)
    case .error:
        return AuroraPalette(backgroundTop: Color(hex: 0xFFF0F1), backgroundBottom: Color(hex: 0xFFE4E6),
                             blobA: Color(hex: 0xFDA4AF), blobB: Color(hex: 0xFCA5A5), blobC: Color(hex: 0xFBCFE8), blobD: Color(hex: 0xFDBA74),
                             accent: Color(hex: 0xE11D48), dark: false)
    }
}

/// Hero 连接卡片的玻璃底色（叠加在模糊极光之上）
func heroGlassTint(for mood: AuroraMood, dark: Bool) -> Color {
    if dark {
        // 深色玻璃卡：深午夜底 + 氛围微染色（≈ Color(white: 0.12).opacity(0.58)）
        switch mood {
        case .idle: return Color(white: 0.12).opacity(0.58)
        case .busy: return Color(hex: 0x150F3A, alpha: 0.60)
        case .connected: return Color(hex: 0x04231A, alpha: 0.60)
        case .keep: return Color(hex: 0x2E2008, alpha: 0.60)
        case .error: return Color(hex: 0x330D15, alpha: 0.62)
        }
    }
    // 浅色玻璃卡：清透霜白 0.68–0.78，保证深墨文字 ≥ 7:1
    switch mood {
    case .idle: return Color.white.opacity(0.72)
    case .busy: return Color(hex: 0xFAF8FF, alpha: 0.74)
    case .connected: return Color(hex: 0xF4FDF9, alpha: 0.74)
    case .keep: return Color(hex: 0xFFFBF2, alpha: 0.76)
    case .error: return Color(hex: 0xFFF5F6, alpha: 0.76)
    }
}

/// 全屏流动极光背景（Aurora Mesh Backdrop）：5 个缓慢漂移的径向光团叠加在上下渐变底色上。
struct AuroraBackdrop: View {
    let mood: AuroraMood

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let palette = auroraPalette(for: mood, dark: dark)
        TimelineView(.animation(minimumInterval: 1.0 / 24.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                draw(in: &context, size: size, palette: palette, time: t)
            }
        }
        .ignoresSafeArea()
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, palette: AuroraPalette, time: TimeInterval) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [palette.backgroundTop, palette.backgroundBottom]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width, y: size.height)
            )
        )
        let maxSide = max(size.width, size.height)
        let radius = maxSide * 0.62

        let pA = time * 0.11
        let pB = time * 0.083 + 1.7
        let pC = time * 0.064 + 3.4

        // 浅色模式光团更柔和，保证直接叠在背景上的说明文字仍 ≥ 4.5:1
        let k: Double = palette.dark ? 1.0 : 0.62
        drawBlob(&context, size: size,
                 center: CGPoint(x: size.width * (0.20 + 0.10 * sin(pA)), y: size.height * (0.16 + 0.07 * cos(pA))),
                 radius: radius, color: palette.blobA, alpha: 0.62 * k)
        drawBlob(&context, size: size,
                 center: CGPoint(x: size.width * (0.82 + 0.09 * cos(pB)), y: size.height * (0.28 + 0.09 * sin(pB))),
                 radius: radius, color: palette.blobB, alpha: 0.52 * k)
        drawBlob(&context, size: size,
                 center: CGPoint(x: size.width * (0.30 + 0.12 * cos(pC)), y: size.height * (0.72 + 0.08 * sin(pC))),
                 radius: radius, color: palette.blobC, alpha: 0.50 * k)
        drawBlob(&context, size: size,
                 center: CGPoint(x: size.width * (0.78 + 0.10 * sin(pC + 1.2)), y: size.height * (0.84 + 0.07 * cos(pA + 0.6))),
                 radius: radius * 0.86, color: palette.blobD, alpha: 0.46 * k)
        drawBlob(&context, size: size,
                 center: CGPoint(x: size.width * (0.52 + 0.14 * sin(pB + 2.1)), y: size.height * (0.50 + 0.12 * cos(pC + 0.4))),
                 radius: radius * 0.72, color: palette.accent, alpha: palette.dark ? 0.20 : 0.10)
    }

    private func drawBlob(_ context: inout GraphicsContext, size: CGSize, center: CGPoint, radius: CGFloat, color: Color, alpha: Double) {
        let colors = Gradient(colors: [
            color.opacity(alpha),
            color.opacity(alpha * 0.42),
            color.opacity(0.0)
        ])
        let blobRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.fill(
            Path(ellipseIn: blobRect),
            with: .radialGradient(colors, center: center, startRadius: 0, endRadius: radius)
        )
    }
}
