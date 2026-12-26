import SwiftUI
import UIKit

/// CFNew 优选 主界面（Dopamine / TrollStore · iOS 15+）：
/// 左上角 `• IPv4 ⌄` 单层菜单 · Hero 连接卡片（呼吸极光晕 + 测速服务胶囊 + 综合分仪表）
/// · 国家筛选胶囊 · ⭐ 收藏 · 候选池（270° 环形分数仪表）· 已连接自动折叠订阅胶囊。
struct ContentView: View {

    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var showHistory = false
    @State private var showSettings = false
    @State private var subscriptionExpanded = true
    @State private var toastTask: DispatchWorkItem?

    private var isRegular: Bool { horizontalSizeClass == .regular }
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

        ZStack {
            AuroraBackdrop(mood: mood)

            ScrollView(showsIndicators: false) {
                HStack(alignment: .top, spacing: 0) {
                    Spacer(minLength: 0)
                    VStack(spacing: 12) {
                        MainTopBarView(
                            onOpenHistory: { showHistory = true },
                            onOpenSettings: { showSettings = true }
                        )
                        SubscriptionCardView(expanded: $subscriptionExpanded)
                        HeroConnectionCardView(mood: mood, accent: palette.accent)
                        if !state.candidatePool.isEmpty {
                            CandidatePoolSection()
                        }
                        FooterHintView()
                    }
                    .frame(maxWidth: isRegular ? 760 : .infinity)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, isRegular ? 24 : 14)
                .padding(.top, 6)
                .padding(.bottom, 36)
            }
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: 0)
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
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(store)
        }
        .sheet(isPresented: $showHistory) {
            HistoryView().environmentObject(store)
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
    @Environment(\.colorScheme) private var colorScheme
    let onOpenHistory: () -> Void
    let onOpenSettings: () -> Void

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(spacing: 8) {
            IpModeMenuPill(
                mode: store.state.ipMode,
                enabled: !store.state.isActiveOrBusy,
                onSelect: { mode in store.setIpMode(mode) }
            )
            Text("CFNew 优选")
                .font(.system(size: 20, weight: .heavy))
                .foregroundColor(CFNewTheme.textPrimary(dark))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .shadow(color: dark ? Color.black.opacity(0.35) : Color.white.opacity(0.55), radius: 4, x: 0, y: 1)
            Spacer(minLength: 4)
            TopBarIconButton(systemName: "clock.arrow.circlepath", label: "切换记录", action: onOpenHistory)
            TopBarIconButton(systemName: "gearshape", label: "设置", action: onOpenSettings)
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
                    .foregroundColor(CFNewTheme.textPrimary(dark))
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
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(CFNewTheme.textPrimary(dark))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
                .submitLabel(.done)
                .onSubmit { store.fetchSubscription() }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(CFNewTheme.fieldFill(dark))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(CFNewTheme.fieldStroke(dark), lineWidth: 0.8)
                )

                // 从剪贴板粘贴订阅链接（紧凑圆形霜白按钮 + 自适应深墨图标，固定 38×38 不被压缩）
                Button {
                    let pasted = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if pasted.isEmpty {
                        store.toast("剪贴板里没有可粘贴的链接")
                    } else {
                        store.setSubscriptionUrl(pasted)
                        dismissKeyboard()
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                }
                .cfnewGlassCircle(tint: CFNewTheme.chipBackground(dark))
                .fixedSize()
                .accessibilityLabel("粘贴剪贴板里的订阅链接")
            }

            Button {
                dismissKeyboard()
                store.fetchSubscription()
            } label: {
                HStack(spacing: 6) {
                    if state.isFetchingSubscription {
                        ProgressView()
                            .scaleEffect(0.8)
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    Text(state.isFetchingSubscription ? "正在拉取订阅…" : "拉取节点")
                        .font(.system(size: 15, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            .cfnewProminentButton(tint: CFNewTheme.accentBlue(dark))
            .disabled(state.isFetchingSubscription)

            Text(state.subscriptionSummary)
                .font(.system(size: 12))
                .foregroundColor(CFNewTheme.textSecondary(dark))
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
                            .foregroundColor(CFNewTheme.textPrimary(dark))
                            .lineLimit(1)
                        Text("Host/SNI: \(selected.tlsServerName) · :\(selected.port) · WS \(String(selected.path.prefix(26)))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(CFNewTheme.textSecondary(dark))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                } else {
                    Text("尚未拉取节点 — 请先填写订阅链接")
                        .font(.system(size: 14))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
                    Spacer(minLength: 0)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(CFNewTheme.surfaceContainerHigh(dark).opacity(dark ? 0.60 : 0.70))
            )
        }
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
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                        .lineLimit(1)
                } else {
                    Text("订阅 · 尚未拉取节点")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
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
                                .scaleEffect(0.65)
                                .progressViewStyle(CircularProgressViewStyle(tint: CFNewTheme.textPrimary(dark)))
                                .frame(width: 14, height: 14)
                        } else {
                            PulsingStatusDot(
                                color: connected ? accent : (mood == .error ? CFNewTheme.errorColor(dark) : CFNewTheme.textTertiary(dark)),
                                pulsing: connected || mood == .keep
                            )
                        }
                        Text(statusText(state))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(CFNewTheme.textPrimary(dark))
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
                }

                // 测速服务胶囊
                HStack(spacing: 8) {
                    Text("测速服务")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
                    Spacer(minLength: 0)
                    ProbeTargetPickerPill(
                        selected: state.probeTarget,
                        enabled: !state.isOptimizing,
                        onSelect: { target in store.setProbeTarget(target) }
                    )
                }

                // 当前生效 IP 读数 / 目标机房说明
                if !state.activeIp.isEmpty {
                    ActiveIpBlock(accent: accent)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("目标机房：\(state.targetCountryOption.displayLabel)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(CFNewTheme.textPrimary(dark))
                        Text(state.targetCountryCode.isEmpty
                             ? "将自动优选最快的 Cloudflare IP 并一键直连"
                             : "只优选 \(state.targetCountryOption.displayLabel) 机房，找不到会明确提示并保持/拒绝连接")
                            .font(.system(size: 12))
                            .foregroundColor(CFNewTheme.textSecondary(dark))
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
                                .foregroundColor(CFNewTheme.textPrimary(dark))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if state.progress.total > 0 {
                                Text("\(state.progress.current)/\(state.progress.total)")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundColor(CFNewTheme.textPrimary(dark))
                            }
                        }
                        if !state.progress.currentIp.isEmpty {
                            Text(state.progress.currentIp)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(CFNewTheme.textSecondary(dark))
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
                            .font(.system(size: 19, weight: .bold))
                        Text(connectButtonTitle(state))
                            .font(.system(size: 17, weight: .bold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                }
                .cfnewProminentButton(tint: state.isActiveOrBusy ? CFNewTheme.accentRose(dark) : CFNewTheme.accentBlue(dark))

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
                                        .progressViewStyle(CircularProgressViewStyle(tint: CFNewTheme.textPrimary(dark)))
                                        .frame(width: 18, height: 18)
                                } else {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 16, weight: .bold))
                                }
                                Text(state.isOptimizing && state.optimizeStage == SwitchReason.slow.label ? "正在重测…" : "太慢了 · 重测")
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                        }
                        .cfnewGlassButton(tint: CFNewTheme.accentRose(dark))
                        .disabled(state.isOptimizing && state.optimizeStage == SwitchReason.slow.label)

                        Button {
                            store.setKeepConnection(!state.keepConnection)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: state.keepConnection ? "lock.fill" : "lock.open")
                                    .font(.system(size: 15, weight: .bold))
                                Text("连接保持")
                                    .font(.system(size: 14, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                        }
                        .cfnewGlassButton(tint: state.keepConnection ? CFNewTheme.warning(dark) : CFNewTheme.textTertiary(dark).opacity(0.45))
                    }
                }

                if let error = state.vpnError, !connected {
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundColor(CFNewTheme.onErrorContainer(dark))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(CFNewTheme.errorContainer(dark).opacity(dark ? 0.85 : 1))
                        )
                        // 错误提示与上方主按钮、下方卡片圆角各留一点呼吸空间，不被底部大圆角压到
                        .padding(.top, 2)
                        .padding(.bottom, 4)
                }
        }
        .padding(16)
        .background(
            Group {
                // 呼吸极光晕（连接 / 优选 / 错误时随呼吸相位明暗）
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
        let measuredName = result?.probeTarget?.displayName ?? ProbeTarget.google.displayName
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
                    .foregroundColor(CFNewTheme.textPrimary(dark))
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
                                    .foregroundColor(favorited ? CFNewTheme.favorite(dark) : CFNewTheme.textSecondary(dark))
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
                    valueColor: result.map { CFNewTheme.latencyAccent($0.effectiveLatencyMs, dark: dark) } ?? CFNewTheme.textPrimary(dark)
                )
                MetricColumn(
                    title: measured ? "\(measuredName) 下载" : "下载速度",
                    value: result.map { String(format: "%.2f MB/s", $0.effectiveSpeedMBps) } ?? "--",
                    valueColor: result.map { CFNewTheme.speedAccent($0.effectiveSpeedMBps, dark: dark) } ?? CFNewTheme.textPrimary(dark)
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
                .foregroundColor(CFNewTheme.textPrimary(dark))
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
    @Environment(\.colorScheme) private var colorScheme
    let keepHeld: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let remainMs = store.state.nextAutoOptimizeAt - context.date.timeIntervalSince1970 * 1000.0
            MetricColumn(
                title: keepHeld ? "连接保持中" : "下次自动优选",
                value: keepHeld ? "仅切网重测" : formatRemaining(remainMs),
                valueColor: CFNewTheme.textPrimary(colorScheme == .dark),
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        let state = store.state
        let ranked = IpRanker.sort(state.candidatePool)
        let subtitle: String = {
            if IpRanker.isRealGoogleMode(ranked) {
                let targetName = IpRanker.measuredTarget(ranked)?.displayName ?? state.probeTarget.displayName
                return "已测 \(ranked.count) 个 · \(targetName) 实测排序 · 点击切换"
            }
            if !ranked.isEmpty && ranked.allSatisfy({ $0.isCfDirectResult }) {
                return "已测 \(ranked.count) 个 · CF 直连排序 · 点击切换"
            }
            return "已测 \(ranked.count) 个 · 综合分排序 · 点击切换"
        }()
        // v1.0.2：Cloudflare 默认直连时只展示干净的「CF 直连」排序；不显示「实测均未通过 / 已回退」提示
        // （「未启用下载测速，已按延迟兜底」这类诚实提示仍保留）
        let cfDirectMode = !state.probeTarget.runsStage2Probe
        let visibleNote: String? = (cfDirectMode && (state.rankingNote?.contains("实测均未通过") == true)) ? nil : state.rankingNote

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text("候选池")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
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
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                    }
                    .cfnewGlassPill(tint: Color.cyan.opacity(dark ? 0.20 : 0.14))
                }
            }

            if let note = visibleNote, !note.isEmpty {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if horizontalSizeClass == .regular {
                // iPad / 常规宽度：两列网格
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(Array(ranked.enumerated()), id: \.element.id) { index, item in
                        CandidateCard(
                            rank: index + 1,
                            result: item,
                            active: item.ipAddress == state.activeIp,
                            favorited: state.favoriteIps.contains(where: { $0.ip == item.ipAddress && $0.port == state.port }),
                            fillWidth: true
                        )
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(Array(ranked.enumerated()), id: \.element.id) { index, item in
                            CandidateCard(
                                rank: index + 1,
                                result: item,
                                active: item.ipAddress == state.activeIp,
                                favorited: state.favoriteIps.contains(where: { $0.ip == item.ipAddress && $0.port == state.port }),
                                fillWidth: false
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        // 与上方 Hero 卡片底部大圆角 + 阴影拉开一点距离，避免「候选池」标题行贴到圆角上
        .padding(.top, 4)
    }
}

private struct CandidateCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    let rank: Int
    let result: SpeedTestResult
    let active: Bool
    let favorited: Bool
    var fillWidth: Bool = false

    var body: some View {
        let dark = colorScheme == .dark
        let dead = IpRanker.isDeadSpeed(result)
        Button {
            store.switchToCandidate(result)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("#\(rank)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(CFNewTheme.rankAccent(dark))
                        if favorited {
                            Text("★")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(CFNewTheme.favorite(dark))
                        }
                        Text("\(result.countryFlag) \(result.regionCode.isEmpty ? "N/A" : result.regionCode.uppercased())")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(CFNewTheme.textPrimary(dark))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    CandidateScoreRing(score: IpRanker.score(result), dead: dead)
                }
                Text(result.ipAddress)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                Text(metricLine)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if active {
                    Text("● 当前使用")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(CFNewTheme.rankAccent(dark))
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(width: fillWidth ? nil : 136, alignment: .leading)
            .frame(maxWidth: fillWidth ? .infinity : nil, alignment: .leading)
            .cfnewGlassCard(cornerRadius: 20, tint: active ? (dark ? Color(hex: 0x07302A, alpha: 0.58) : Color(hex: 0x0D9488, alpha: 0.16)) : .clear)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private var metricLine: String {
        if result.isRealMeasured {
            let badge = result.probeTarget?.tileBadge ?? "G"
            return String(format: "%@ %.0fms · %.1f MB/s", badge, result.effectiveLatencyMs, result.effectiveSpeedMBps)
        }
        // v1.0.2：Cloudflare 直连候选卡片带「CF」徽标
        if result.isCfDirectResult {
            return String(format: "CF %.0fms · %.1f MB/s", result.effectiveLatencyMs, result.effectiveSpeedMBps)
        }
        return String(format: "%.0fms · %.1f MB/s", result.effectiveLatencyMs, result.effectiveSpeedMBps)
    }
}

// MARK: - 底部自动化说明

private struct FooterHintView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    private var dark: Bool { colorScheme == .dark }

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
            return parts.joined(separator: " · ")
        }()
        let cfDirectMode = !state.probeTarget.runsStage2Probe
        let visibleNote: String? = (cfDirectMode && (state.rankingNote?.contains("实测均未通过") == true)) ? nil : state.rankingNote
        let honestNote = visibleNote ?? IpRanker.rankingRuleText(state.probeTarget)

        VStack(alignment: .leading, spacing: 4) {
            Text("自动化：\(automation)")
                .font(.system(size: 11))
                .foregroundColor(CFNewTheme.textSecondary(dark))
            if cfDirectMode {
                Text("\(honestNote)。Cloudflare 默认：仅测 CF 边缘直连延迟与下载速度（最快，不启动临时代理二次探测）；切换 IP 为热重载，不中断代理服务。")
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("\(honestNote)。双阶段真·\(state.probeTarget.displayName) 实测\(state.realProbeEnabled ? "已开启" : "已关闭")：先快筛前 \(RealProbeSpec.topN) 个候选，再经真实节点测 \(state.probeTarget.displayName) 延迟与下载速度；切换 IP 为热重载，不中断代理服务。")
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
