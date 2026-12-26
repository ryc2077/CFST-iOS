import SwiftUI

// MARK: - 顶栏图标按钮

struct TopBarIconButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 38, height: 38)
                .foregroundColor(CFNewTheme.textPrimary(colorScheme == .dark))
        }
        .cfnewGlassCircle()
        .accessibilityLabel(label)
    }
}

// MARK: - 胶囊标签

struct TonalPill: View {
    let text: String
    var containerColor: Color
    var contentColor: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundColor(contentColor)
            .background(containerColor)
            .clipShape(Capsule())
    }
}

/// Hero / 候选卡片内的次级胶囊（毛玻璃底）
struct GlassChip: View {
    let text: String
    var tint: Color? = nil
    var emphasize: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: emphasize ? .bold : .semibold))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundColor(CFNewTheme.textPrimary(colorScheme == .dark))
            .cfnewGlassPill(tint: tint ?? CFNewTheme.chipBackground(colorScheme == .dark))
    }
}

// MARK: - 左上角 IP 模式菜单（• IPv4 ⌄ / • IPv6 ⌄ / • 双栈 ⌄）

struct IpModeMenuPill: View {
    let mode: IPMode
    let enabled: Bool
    let onSelect: (IPMode) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private func dotColor(_ m: IPMode) -> Color {
        let dark = colorScheme == .dark
        switch m {
        case .ipv4: return dark ? Color(hex: 0x22D3EE) : Color(hex: 0x0891B2)
        case .ipv6: return dark ? Color(hex: 0xA78BFA) : Color(hex: 0x7C3AED)
        case .dualStack: return dark ? Color(hex: 0x2DD4BF) : Color(hex: 0x0D9488)
        }
    }

    var body: some View {
        let dark = colorScheme == .dark
        Menu {
            ForEach(IPMode.allCases, id: \.rawValue) { item in
                Button {
                    onSelect(item)
                } label: {
                    if item == mode {
                        Label("\(item.title) · \(item.detail)", systemImage: "checkmark")
                    } else {
                        Text("\(item.title) · \(item.detail)")
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor(mode))
                    .frame(width: 7, height: 7)
                Text(mode.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(0.75)
            }
            .foregroundColor(CFNewTheme.textPrimary(dark))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
        }
        .cfnewGlassPill()
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.6)
        .accessibilityLabel("网络模式 \(mode.title)")
    }
}

// MARK: - 国家筛选胶囊（🌐 不限国家 ⌄）

struct CountryPickerPill: View {
    let selected: CountryFilterOption
    let enabled: Bool
    let onSelect: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        Menu {
            ForEach(ColoCountryMapper.selectableCountries) { option in
                Button {
                    onSelect(option.code)
                } label: {
                    if option.code == selected.code {
                        Label("\(option.flag) \(option.name)", systemImage: "checkmark")
                    } else {
                        Text("\(option.flag) \(option.name)")
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selected.code.isEmpty ? "🌐" : selected.flag)
                Text(selected.code.isEmpty ? "不限国家" : selected.name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(0.75)
            }
            .foregroundColor(CFNewTheme.textPrimary(dark))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
        }
        .cfnewGlassPill()
        .disabled(!enabled)
        .accessibilityLabel("国家筛选 \(selected.displayLabel)")
    }
}

// MARK: - 测速服务胶囊（🔍 Google ⌄）

struct ProbeTargetPickerPill: View {
    let selected: ProbeTarget
    let enabled: Bool
    let onSelect: (ProbeTarget) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        Menu {
            // v1.0.2：`☁️ Cloudflare 默认` 固定排第一（默认），其余 6 个服务紧随其后可选
            ForEach(ProbeTarget.allCases) { target in
                Button {
                    onSelect(target)
                } label: {
                    let title = "\(target.emoji) \(target.displayName) · \(target.descriptionText)"
                    if target == selected {
                        Label(title, systemImage: "checkmark")
                    } else {
                        Text(title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text("\(selected.emoji) \(selected.pillName)")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.80)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .opacity(0.75)
            }
            .foregroundColor(CFNewTheme.textPrimary(dark))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
        }
        .cfnewGlassPill(tint: Color.cyan.opacity(dark ? 0.18 : 0.14))
        .disabled(!enabled)
        .accessibilityLabel("测速服务 \(selected.displayName)")
    }
}

// MARK: - 指标列

struct MetricColumn: View {
    let title: String
    let value: String
    let valueColor: Color
    var alignTrailing: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        VStack(alignment: alignTrailing ? .trailing : .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(CFNewTheme.textSecondary(dark))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundColor(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: alignTrailing ? .trailing : .leading)
    }
}

// MARK: - 脉冲状态光点

struct PulsingStatusDot: View {
    let color: Color
    let pulsing: Bool

    var body: some View {
        if pulsing {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                Canvas { context, size in
                    let r = min(size.width, size.height) / 2
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let ring = r * (0.42 + 0.58 * t)
                    context.stroke(
                        Path(ellipseIn: CGRect(x: center.x - ring, y: center.y - ring, width: ring * 2, height: ring * 2)),
                        with: .color(color.opacity((1 - t) * 0.60)),
                        lineWidth: 1.3
                    )
                    let halo = r * (0.40 + 0.60 * t)
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - halo, y: center.y - halo, width: halo * 2, height: halo * 2)),
                        with: .color(color.opacity((1 - t) * 0.22))
                    )
                    let dot = r * 0.40
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)),
                        with: .color(color)
                    )
                }
            }
            .frame(width: 14, height: 14)
        } else {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .frame(width: 14, height: 14)
        }
    }
}

// MARK: - 候选池迷你环形分数仪表（270° 弧 + 中间分数）

struct CandidateScoreRing: View {
    let score: Int
    let dead: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let tierColor = CFNewTheme.scoreTierColor(score: score, dead: dead, dark: dark)
        let fraction = dead ? 0.0 : min(max(Double(score) / 100.0, 0), 1)
        ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(CFNewTheme.ringTrack(dark), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(135))
            if fraction > 0 {
                Circle()
                    .trim(from: 0, to: 0.75 * CGFloat(fraction))
                    .stroke(tierColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(135))
            }
            Text(dead ? "0速" : "\(score)")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(dead ? CFNewTheme.textTertiary(dark) : CFNewTheme.textPrimary(dark))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(width: 38, height: 38)
    }
}

// MARK: - 真实测速波形（只用候选池 / 历史里的真实数据画一条发光波形）

enum HeroWaveformData {
    /// 从候选池（或最近切换记录）提取归一化速度序列；没有可用数据返回 nil
    static func build(pool: [SpeedTestResult], history: [SwitchRecord]) -> [Double]? {
        var speeds: [Double] = pool.map { $0.effectiveSpeedMBps }.filter { $0.isFinite && $0 > 0 }
        if speeds.count < 2 {
            let hist = history.prefix(9).map { $0.displaySpeedMBps }.filter { $0.isFinite && $0 > 0 }
            if hist.count >= 2 { speeds = hist }
        }
        guard speeds.count >= 2 else { return nil }
        let maxValue = max(speeds.max() ?? 1, 0.0001)
        return speeds.map { max(0.05, min(1.0, $0 / maxValue)) }
    }
}

struct HeroWaveformStrip: View {
    let series: [Double]
    let accent: Color

    var body: some View {
        Canvas { context, size in
            guard series.count >= 2 else { return }
            var path = Path()
            let step = size.width / CGFloat(series.count - 1)
            for (i, value) in series.enumerated() {
                let x = CGFloat(i) * step
                let y = size.height * (1.0 - CGFloat(value)) * 0.86 + size.height * 0.07
                if i == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    let prevX = CGFloat(i - 1) * step
                    let prevValue = series[i - 1]
                    let prevY = size.height * (1.0 - CGFloat(prevValue)) * 0.86 + size.height * 0.07
                    let mid = (prevX + x) / 2
                    path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: mid, y: prevY), control2: CGPoint(x: mid, y: y))
                }
            }
            context.stroke(path, with: .color(accent.opacity(0.90)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(height: 40)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.adaptive(light: 0x141C30, lightAlpha: 0.06, dark: 0x000000, darkAlpha: 0.10))
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Toast

struct ToastView: View {
    let message: String

    var body: some View {
        // 浅色 / 深色都用不透明的深墨胶囊 + 亮白字，始终 ≥ 12:1
        Text(message)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(Color(hex: 0xF5F7FF))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                Capsule()
                    .fill(Color(hex: 0x141C30, alpha: 0.92))
                    .overlay(
                        Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                    )
            )
            .padding(.horizontal, 24)
    }
}

// MARK: - 设置页通用小组件

struct SettingsSectionCard<Content: View>: View {
    let title: String
    let content: Content

    @Environment(\.colorScheme) private var colorScheme

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(CFNewTheme.textPrimary(colorScheme == .dark))
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cfnewGlassCard(cornerRadius: 22)
    }
}

struct SelectableRow: View {
    let title: String
    let subtitle: String?
    let selected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(selected ? CFNewTheme.primary(dark) : CFNewTheme.textTertiary(dark))
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: selected ? .bold : .semibold))
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                        .multilineTextAlignment(.leading)
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(CFNewTheme.textSecondary(dark))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}
