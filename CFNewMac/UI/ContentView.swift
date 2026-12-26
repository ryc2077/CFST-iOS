import SwiftUI
import AppKit

/// CFNew 优选 · macOS 主窗口：左侧玻璃侧边栏（仪表盘 | 历史与收藏 | 设置）+ 右侧页面。
struct ContentView: View {

    @EnvironmentObject private var store: AppStore
    @State private var page: MainPage = .dashboard

    var body: some View {
        let state = store.state
        let connected = state.vpnStatus == .connected
        let mood = auroraMood(
            for: state.vpnStatus,
            keepConnection: state.keepConnection,
            hasError: state.vpnError != nil && !connected
        )

        ZStack {
            AuroraBackdrop(mood: mood)

            HStack(spacing: 0) {
                SidebarView(page: $page)
                    .frame(width: 200)
                    .padding(.leading, 10)
                    .padding(.vertical, 10)

                Group {
                    switch page {
                    case .dashboard:
                        DashboardView()
                    case .history:
                        HistoryView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = state.toastMessage {
                ToastView(message: toast)
                    .padding(.bottom, 26)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .animation(.easeInOut(duration: 0.22), value: state.toastId)
            }
        }
    }
}

enum MainPage: String, CaseIterable {
    case dashboard
    case history
    case settings

    var title: String {
        switch self {
        case .dashboard: return "仪表盘"
        case .history: return "历史与收藏"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "gauge"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        }
    }
}

// MARK: - 侧边栏

private struct SidebarView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var page: MainPage

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.shield.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(Color(hex: 0x4FD8E0))
                VStack(alignment: .leading, spacing: 1) {
                    Text("CFNew 优选")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundColor(.white)
                    Text("macOS · Apple Silicon")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)

            VStack(spacing: 4) {
                ForEach(MainPage.allCases, id: \.self) { item in
                    sidebarButton(item)
                }
            }
            .padding(.top, 4)

            Spacer(minLength: 0)

            statusMiniCard
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .cfnewGlassCard(cornerRadius: 24)
    }

    private func sidebarButton(_ item: MainPage) -> some View {
        let selected = page == item
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) { page = item }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 20)
                Text(item.title)
                    .font(.system(size: 14, weight: selected ? .bold : .semibold))
                Spacer(minLength: 0)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color.cyan.opacity(0.24) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var statusMiniCard: some View {
        let state = store.state
        let connected = state.vpnStatus == .connected
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(connected ? CFNewTheme.success(true) : Color.white.opacity(0.45))
                    .frame(width: 8, height: 8)
                Text(sidebarStatusText(state))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            if let r = state.activeResult, !state.activeIp.isEmpty {
                Text("\(r.countryFlag) \(r.countryName) · \(String(format: "%.0f ms", r.effectiveLatencyMs))")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.82))
                    .lineLimit(1)
                Text(state.activeIp)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.6))
                    .lineLimit(1)
            }
            Text("\(state.runMode.shortLabel) · \(state.networkLabel)")
                .font(.system(size: 10))
                .foregroundColor(.white.opacity(0.6))
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CFNewTheme.chipBackground(true))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sidebarStatusText(_ state: AppState) -> String {
        switch state.vpnStatus {
        case .connected: return state.isOptimizing ? "已连接 · 优选新 IP 中" : "已连接"
        case .connecting: return "正在连接…"
        case .optimizing: return "正在优选 IP…"
        case .disconnected: return "未连接"
        }
    }
}

// MARK: - 仪表盘（原 iOS 主界面）

struct DashboardView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    @State private var subscriptionExpanded = true

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        let state = store.state
        let connected = state.vpnStatus == .connected
        let mood = auroraMood(
            for: state.vpnStatus,
            keepConnection: state.keepConnection,
            hasError: state.vpnError != nil && !connected
        )
        let palette = auroraPalette(for: mood, dark: dark)

        ScrollView(showsIndicators: false) {
            HStack(alignment: .top, spacing: 0) {
                Spacer(minLength: 0)
                VStack(spacing: 12) {
                    MainTopBarView()
                    SubscriptionCardView(expanded: $subscriptionExpanded)
                    HeroConnectionCardView(mood: mood, accent: palette.accent)
                    if !state.candidatePool.isEmpty {
                        CandidatePoolSection()
                    }
                    FooterHintView()
                }
                .frame(maxWidth: 780)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 36)
        }
        .onChange(of: state.vpnStatus) { newValue in
            subscriptionExpanded = newValue != .connected
        }
        .onAppear {
            subscriptionExpanded = !connected
        }
    }
}

// MARK: - 顶栏

private struct MainTopBarView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        HStack(spacing: 8) {
            IpModeMenuPill(
                mode: store.state.ipMode,
                enabled: !store.state.isActiveOrBusy,
                onSelect: { mode in store.setIpMode(mode) }
            )
            Text("CFNew 优选")
                .font(.system(size: 20, weight: .heavy))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .shadow(color: Color.black.opacity(0.25), radius: 4, x: 0, y: 1)
            Spacer(minLength: 4)
            GlassChip(text: store.state.runMode.shortLabel, emphasize: true)
            GlassChip(text: store.state.networkLabel)
        }
        .padding(.top, 4)
    }
}

// MARK: - 订阅卡片（连接后自动折叠为 1 行玻璃胶囊）

private struct SubscriptionCardView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Binding var expanded: Bool

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        Group {
            if expanded {
                expandedBody
            } else {
                collapsedRow
            }
        }
        .frame(maxWidth: .infinity)
        .cfnewGlassCard(cornerRadius: 26)
    }

    // 展开体
    private var expandedBody: some View {
        let state = store.state
        let selected = state.selectedNode
        let connected = state.vpnStatus == .connected
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "cloud")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(CFNewTheme.primary(dark))
                Text("订阅")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Spacer(minLength: 0)
                TonalPill(
                    text: state.nodes.isEmpty ? "未拉取" : "\(state.nodes.count) 个节点",
                    containerColor: state.nodes.isEmpty ? CFNewTheme.surfaceContainerHigh(dark) : CFNewTheme.secondaryContainer(dark),
                    contentColor: state.nodes.isEmpty ? CFNewTheme.onSurfaceVariant(dark) : CFNewTheme.onSecondaryContainer(dark)
                )
                if connected {
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) { expanded = false }
                    } label: {
                        HStack(spacing: 1) {
                            Text("收起")
                                .font(.system(size: 11, weight: .semibold))
                            Image(systemName: "chevron.up")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundColor(CFNewTheme.primary(dark))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }

            HStack(spacing: 8) {
                TextField("粘贴 cfnew 订阅链接，或 vless:// / trojan:// 链接", text: Binding(
                    get: { store.state.subscriptionUrl },
                    set: { store.setSubscriptionUrl($0) }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(.white)
                .autocorrectionDisabled(true)
                .onSubmit { store.fetchSubscription() }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(dark ? 0.26 : 0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                )

                if state.nodes.isEmpty {
                    Button {
                        store.fetchSubscription()
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 40, height: 38)
                            .foregroundColor(.white)
                    }
                    .cfnewProminentButton(tint: Color.cyan)
                    .disabled(state.isFetchingSubscription)
                }
            }

            Button {
                store.fetchSubscription()
            } label: {
                HStack(spacing: 6) {
                    if state.isFetchingSubscription {
                        ProgressView()
                            .scaleEffect(0.7)
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Text(state.isFetchingSubscription ? "正在拉取订阅…" : "拉取节点")
                        .font(.system(size: 15, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .cfnewProminentButton(tint: Color(hex: 0x0EA5E9))
            .disabled(state.isFetchingSubscription)

            Text(state.subscriptionSummary)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.72))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if let warning = state.subscriptionWarning, !warning.isEmpty {
                Text(warning)
                    .font(.system(size: 12))
                    .foregroundColor(CFNewTheme.onErrorContainer(dark))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(CFNewTheme.errorContainer(dark).opacity(dark ? 0.85 : 1))
                    )
            }

            nodeSelector(selected: selected)
        }
        .padding(14)
    }

    @ViewBuilder
    private func nodeSelector(selected: CfNewNode?) -> some View {
        let state = store.state
        let disabled = state.nodes.isEmpty || state.isActiveOrBusy
        Menu {
            ForEach(state.nodes) { node in
                Button {
                    store.selectNode(node.stableKey)
                } label: {
                    if node.stableKey == selected?.stableKey {
                        Label("\(node.displayName) · \(node.proxyProtocol.label) WS · \(node.tlsServerName) · :\(node.port)", systemImage: "checkmark")
                    } else {
                        Text("\(node.displayName) · \(node.proxyProtocol.label) WS · \(node.tlsServerName) · :\(node.port)")
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                if let selected = selected {
                    TonalPill(
                        text: selected.proxyProtocol.label,
                        containerColor: selected.proxyProtocol == .vless ? CFNewTheme.primaryContainer(dark) : CFNewTheme.tertiaryContainer(dark),
                        contentColor: selected.proxyProtocol == .vless ? CFNewTheme.onPrimaryContainer(dark) : CFNewTheme.onTertiaryContainer(dark)
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text("Host/SNI: \(selected.tlsServerName) · :\(selected.port) · WS \(String(selected.path.prefix(26)))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.62))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: 460, alignment: .leading)
                } else {
                    Text("尚未拉取节点 — 请先填写订阅链接")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.62))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .fixedSize(horizontal: true, vertical: false)
        }
        // v1.0.1：borderlessButton + fixedSize，不再被 macOS 26 的默认菜单按钮压成只剩箭头；箭头由系统单一指示器提供
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: true, vertical: false)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(CFNewTheme.surfaceContainerHigh(dark).opacity(0.60))
        )
        .disabled(disabled)
        .opacity(disabled ? 0.65 : 1.0)
    }

    // 折叠体（已连接时的 1 行玻璃胶囊）
    private var collapsedRow: some View {
        let selected = store.state.selectedNode
        return Button {
            withAnimation(.easeInOut(duration: 0.22)) { expanded = true }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "cloud")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(CFNewTheme.primary(dark))
                if let selected = selected {
                    TonalPill(
                        text: selected.proxyProtocol.label,
                        containerColor: selected.proxyProtocol == .vless ? CFNewTheme.primaryContainer(dark) : CFNewTheme.tertiaryContainer(dark),
                        contentColor: selected.proxyProtocol == .vless ? CFNewTheme.onPrimaryContainer(dark) : CFNewTheme.onTertiaryContainer(dark)
                    )
                    Text(selected.displayName)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                } else {
                    Text("订阅 · 尚未拉取节点")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white.opacity(0.66))
                }
                Spacer(minLength: 0)
                Text("展开")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(CFNewTheme.primary(dark))
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(CFNewTheme.primary(dark))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Hero 连接卡片

private struct HeroConnectionCardView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    let mood: AuroraMood
    let accent: Color

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        let state = store.state
        let connected = state.vpnStatus == .connected
        let busy = state.isBusy
        let tint = heroGlassTint(for: mood, dark: dark)

        VStack(alignment: .leading, spacing: 12) {
            // 状态胶囊 + 国家筛选胶囊
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    if busy {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 14, height: 14)
                    } else {
                        PulsingStatusDot(
                            color: connected ? accent : (mood == .error ? CFNewTheme.errorColor(dark) : Color.white.opacity(0.65)),
                            pulsing: connected || mood == .keep
                        )
                    }
                    Text(statusText(state))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CFNewTheme.chipBackground(dark))
                .clipShape(Capsule())

                Spacer(minLength: 4)

                CountryPickerPill(
                    selected: state.targetCountryOption,
                    enabled: true,
                    onSelect: { code in store.setTargetCountryCode(code) }
                )
                .layoutPriority(1)
            }

            // 测速服务胶囊（标签 + 胶囊同一水平线，完整显示「☁️ Cloudflare 默认」不截断）
            HStack(alignment: .center, spacing: 8) {
                Text("测速服务")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white.opacity(0.78))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                ProbeTargetPickerPill(
                    selected: state.probeTarget,
                    enabled: !state.isOptimizing,
                    onSelect: { target in store.setProbeTarget(target) }
                )
                .layoutPriority(1)
            }

            // 当前生效 IP 读数 / 目标机房说明
            if !state.activeIp.isEmpty {
                ActiveIpBlock(accent: accent)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("目标机房：\(state.targetCountryOption.displayLabel)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                    Text(state.targetCountryCode.isEmpty
                         ? "将自动优选最快的 Cloudflare IP 并一键直连"
                         : "只优选 \(state.targetCountryOption.displayLabel) 机房，找不到会明确提示并保持/拒绝连接")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // 实时测速波形（只用真实数据）
            if connected || busy {
                if let wave = HeroWaveformData.build(pool: state.candidatePool, history: state.switchHistory) {
                    HeroWaveformStrip(series: wave, accent: accent)
                }
            }

            // 优选进度
            if state.isOptimizing {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("\(state.optimizeStage.isEmpty ? "优选" : state.optimizeStage)：\(state.progress.status)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.88))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if state.progress.total > 0 {
                            Text("\(state.progress.current)/\(state.progress.total)")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.88))
                        }
                    }
                    if !state.progress.currentIp.isEmpty {
                        Text(state.progress.currentIp)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    ProgressView(value: state.progressFraction)
                        .progressViewStyle(.linear)
                        .tint(accent)
                }
            }

            // 主按钮：一键连接 / 取消 / 断开
            Button {
                if state.isActiveOrBusy {
                    store.disconnect()
                } else {
                    store.connect()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: state.isActiveOrBusy ? "stop.fill" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                    Text(connectButtonTitle(state))
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .cfnewProminentButton(tint: state.isActiveOrBusy ? Color(hex: 0xE11D48) : Color(hex: 0x0EA5E9))

            // 「太慢了 · 重测」+「连接保持」并排（连接后显示）
            if connected {
                HStack(spacing: 10) {
                    Button {
                        store.onSlowButtonPressed()
                    } label: {
                        HStack(spacing: 6) {
                            if state.isOptimizing && state.optimizeStage == SwitchReason.slow.label {
                                ProgressView()
                                    .scaleEffect(0.7)
                                    .frame(width: 18, height: 18)
                            } else {
                                Image(systemName: "bolt.fill")
                                    .font(.system(size: 15, weight: .bold))
                            }
                            Text(state.isOptimizing && state.optimizeStage == SwitchReason.slow.label ? "正在重测…" : "太慢了 · 重测")
                                .font(.system(size: 14, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .cfnewGlassButton(tint: Color(hex: 0xE11D48))
                    .disabled(state.isOptimizing && state.optimizeStage == SwitchReason.slow.label)

                    Button {
                        store.setKeepConnection(!state.keepConnection)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: state.keepConnection ? "lock.fill" : "lock.open")
                                .font(.system(size: 14, weight: .bold))
                            Text("连接保持")
                                .font(.system(size: 14, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                    .cfnewGlassButton(tint: state.keepConnection ? Color(hex: 0xD97706) : Color.white.opacity(0.35))
                }
            }

            if let error = state.vpnError, !connected {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundColor(CFNewTheme.onErrorContainer(dark))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(CFNewTheme.errorContainer(dark).opacity(dark ? 0.85 : 1))
                    )
            }
        }
        .padding(16)
        .background(
            Group {
                if connected || busy || mood == .error {
                    BreathingGlow(accent: accent, intensity: (connected || busy) ? 1.0 : 0.6)
                        .allowsHitTesting(false)
                }
            }
        )
        .frame(maxWidth: .infinity)
        .cfnewGlassCard(cornerRadius: 32, tint: tint)
    }

    private func statusText(_ state: AppState) -> String {
        switch state.vpnStatus {
        case .connected: return state.isOptimizing ? "已连接 · 优选新 IP 中" : "已连接"
        case .connecting: return "正在连接…"
        case .optimizing: return "正在优选 IP…"
        case .disconnected: return "未连接"
        }
    }

    private func connectButtonTitle(_ state: AppState) -> String {
        switch state.vpnStatus {
        case .connected: return "断开连接"
        case .optimizing, .connecting: return "取消"
        case .disconnected: return "一键连接"
        }
    }
}

/// 呼吸极光晕：卡片右上角同色系柔光（只在绘制阶段随呼吸相位明暗）
private struct BreathingGlow: View {
    let accent: Color
    let intensity: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let phase = (sin(timeline.date.timeIntervalSinceReferenceDate * 3.7) + 1) / 2
            let breath = (0.06 + 0.08 * phase) * intensity
            GeometryReader { geo in
                Circle()
                    .fill(
                        RadialGradient(
                            gradient: Gradient(stops: [
                                .init(color: accent.opacity(breath), location: 0.0),
                                .init(color: accent.opacity(breath * 0.35), location: 0.5),
                                .init(color: accent.opacity(0.0), location: 1.0)
                            ]),
                            center: .center,
                            startRadius: 0,
                            endRadius: max(geo.size.width, geo.size.height) * 0.66
                        )
                    )
                    .frame(width: max(geo.size.width, geo.size.height) * 1.3, height: max(geo.size.width, geo.size.height) * 1.3)
                    .position(x: geo.size.width * 0.84, y: geo.size.height * 0.10)
            }
        }
    }
}

// MARK: - 当前生效 IP 读数块

private struct ActiveIpBlock: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    let accent: Color

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        let state = store.state
        let result = state.activeResult
        let keepHeld = state.keepConnection
        let measured = result?.isRealMeasured == true
        let measuredName = result?.probeTarget?.displayName ?? state.probeTarget.displayName
        let favorited = state.favoriteIps.contains(where: { $0.ip == result?.ipAddress && $0.port == state.port })

        VStack(alignment: .leading, spacing: 6) {
            // 国家 · Colo · 网络 · 目标
            HStack(spacing: 6) {
                if let result = result {
                    GlassChip(text: "\(result.countryFlag) \(result.countryName)")
                    GlassChip(text: result.regionCode.isEmpty ? "N/A" : result.regionCode.uppercased())
                }
                GlassChip(text: state.networkLabel)
                Spacer(minLength: 0)
                GlassChip(text: "目标 \(state.targetCountryOption.flag)\(state.targetCountryCode.isEmpty ? " 不限" : " \(state.targetCountryOption.name)")")
            }

            HStack(alignment: .top, spacing: 8) {
                Text(state.activeIp)
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .textSelection(.enabled)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let result = result {
                    VStack(alignment: .trailing, spacing: 4) {
                        HStack(spacing: 6) {
                            Button {
                                store.toggleFavoriteCurrent()
                            } label: {
                                Image(systemName: favorited ? "star.fill" : "star")
                                    .font(.system(size: 14, weight: .semibold))
                                    .frame(width: 32, height: 32)
                                    .foregroundColor(favorited ? Color(hex: 0xFFC107) : .white)
                            }
                            .cfnewGlassCircle(tint: CFNewTheme.chipBackground(dark))
                            .accessibilityLabel(favorited ? "已收藏，点按取消" : "收藏当前 IP")

                            GlassChip(text: IpRanker.activeBadgeText(result))
                        }
                        if let chip = IpRanker.realChipText(result) {
                            GlassChip(text: chip, emphasize: true)
                        }
                    }
                }
            }

            // 指标列
            HStack(alignment: .top, spacing: 8) {
                MetricColumn(
                    title: measured ? "\(measuredName) 延迟" : "延迟",
                    value: result.map { String(format: "%.1f ms", $0.effectiveLatencyMs) } ?? "--",
                    valueColor: result.map { CFNewTheme.latencyAccent($0.effectiveLatencyMs, dark: dark) } ?? .white
                )
                MetricColumn(
                    title: measured ? "\(measuredName) 下载" : "下载速度",
                    value: result.map { String(format: "%.2f MB/s", $0.effectiveSpeedMBps) } ?? "--",
                    valueColor: result.map { CFNewTheme.speedAccent($0.effectiveSpeedMBps, dark: dark) } ?? .white
                )
                CountdownMetricColumn(keepHeld: keepHeld)
            }

            if keepHeld {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text("连接保持中 · 仅切网重测")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CFNewTheme.chipBackground(dark))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

/// 下次自动优选倒计时（每秒刷新）
private struct CountdownMetricColumn: View {
    @EnvironmentObject private var store: AppStore
    let keepHeld: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let remainMs = store.state.nextAutoOptimizeAt - context.date.timeIntervalSince1970 * 1000.0
            MetricColumn(
                title: keepHeld ? "连接保持中" : "下次自动优选",
                value: keepHeld ? "仅切网重测" : formatRemaining(remainMs),
                valueColor: .white,
                alignTrailing: true
            )
        }
    }

    private func formatRemaining(_ remainMs: Double) -> String {
        if remainMs <= 0 { return "即将开始" }
        let totalSec = Int(remainMs / 1000.0)
        let min = totalSec / 60
        let sec = totalSec % 60
        if min >= 60 {
            return String(format: "%d:%02d:%02d", min / 60, min % 60, sec)
        }
        return String(format: "%d:%02d", min, sec)
    }
}

// MARK: - 候选池（点击切换 · 270° 环形分数仪表）

private struct CandidatePoolSection: View {
    @EnvironmentObject private var store: AppStore

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 8, alignment: .top)]

    var body: some View {
        let state = store.state
        let ranked = IpRanker.sort(state.candidatePool)
        let subtitle: String = {
            if IpRanker.isRealGoogleMode(ranked) {
                let targetName = IpRanker.measuredTarget(ranked)?.displayName ?? state.probeTarget.displayName
                return "已测 \(ranked.count) 个 · \(targetName) 实测排序 · 点击切换"
            }
            if state.probeTarget == .cloudflare {
                return "已测 \(ranked.count) 个 · ☁️ Cloudflare 默认（CF 直连）排序 · 点击切换"
            }
            return "已测 \(ranked.count) 个 · 综合分排序 · 点击切换"
        }()

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text("候选池")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if state.vpnStatus == .connected {
                    Button {
                        store.manualReoptimize()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11, weight: .semibold))
                            Text("重新优选")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .foregroundColor(.white)
                    }
                    .cfnewGlassPill(tint: Color.cyan.opacity(0.20))
                }
            }

            if let note = state.rankingNote, !note.isEmpty {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(Array(ranked.enumerated()), id: \.element.id) { index, item in
                    CandidateCard(
                        rank: index + 1,
                        result: item,
                        active: item.ipAddress == state.activeIp,
                        favorited: state.favoriteIps.contains(where: { $0.ip == item.ipAddress && $0.port == state.port })
                    )
                }
            }
        }
    }
}

private struct CandidateCard: View {
    @EnvironmentObject private var store: AppStore
    let rank: Int
    let result: SpeedTestResult
    let active: Bool
    let favorited: Bool

    var body: some View {
        let dead = IpRanker.isDeadSpeed(result)
        Button {
            store.switchToCandidate(result)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("#\(rank)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(hex: 0x67E8F9))
                        if favorited {
                            Text("★")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(Color(hex: 0xFFC107))
                        }
                        Text("\(result.countryFlag) \(result.regionCode.isEmpty ? "N/A" : result.regionCode.uppercased())")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    CandidateScoreRing(score: IpRanker.score(result), dead: dead)
                }
                Text(result.ipAddress)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                Text(metricLine)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if active {
                    Text("● 当前使用")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(Color(hex: 0x67E8F9))
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cfnewGlassCard(cornerRadius: 20, tint: active ? Color(hex: 0x07302A, alpha: 0.58) : .clear)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var metricLine: String {
        if result.isRealMeasured {
            let badge = result.probeTarget?.tileBadge ?? "G"
            return String(format: "%@ %.0fms · %.1f MB/s", badge, result.effectiveLatencyMs, result.effectiveSpeedMBps)
        }
        // ☁️ Cloudflare 默认：候选卡片带短徽标 CF
        let prefix = store.state.probeTarget == .cloudflare ? "CF " : ""
        return String(format: "%@%.0fms · %.1f MB/s", prefix, result.effectiveLatencyMs, result.effectiveSpeedMBps)
    }
}

// MARK: - 底部自动化说明

private struct FooterHintView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let state = store.state
        let automation: String = {
            var parts: [String] = []
            if state.keepConnection {
                parts.append("连接保持中（定时暂停）")
            } else if state.periodicIntervalMs > 0 {
                parts.append("定时 \(state.autoOptimizeMinutes) 分钟")
            } else {
                parts.append("定时关闭")
            }
            parts.append("切网自动优选\(state.autoOnNetworkChange ? "开" : "关")")
            parts.append("国家筛选 \(state.targetCountryOption.displayLabel)")
            parts.append("运行模式 \(state.runMode.shortLabel)")
            return parts.joined(separator: " · ")
        }()
        let honestNote = state.rankingNote ?? IpRanker.rankingRuleText
        let probeNote: String = {
            if state.probeTarget == .cloudflare {
                return "当前测速服务：☁️ Cloudflare 默认（CF 直连）—— 仅测 Cloudflare 边缘直连延迟与下载速度，不启动临时 sing-box 二次探测；切换 IP 会重载本地代理配置（系统代理模式中断约半秒）。"
            }
            return "双阶段真·\(state.probeTarget.displayName) 实测\(state.realProbeEnabled ? "已开启" : "已关闭")：先快筛前 \(RealProbeSpec.topN) 个候选，再起临时 sing-box 探测进程测 \(state.probeTarget.displayName) 延迟与下载速度；切换 IP 会重载本地代理配置（系统代理模式中断约半秒）。"
        }()

        VStack(alignment: .leading, spacing: 4) {
            Text("自动化：\(automation)")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.68))
            Text("\(honestNote)。\(probeNote)")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
