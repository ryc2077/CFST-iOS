import SwiftUI
import UIKit

/// 设置页（对应 Android SettingsScreen v1.0.13）：
/// 网络与代理 · 分流规则 · 优选参数 · 自动优选 · 内核与排查。
struct SettingsView: View {

    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.presentationMode) private var presentationMode

    @State private var showConfigSheet = false
    @State private var showResetConfirm = false
    @State private var customPortText = ""
    @State private var speedLimitText = ""
    @State private var latencyLimitText = ""
    @State private var customDirectText = ""
    @State private var customProxyText = ""

    private var isRegular: Bool { horizontalSizeClass == .regular }
    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        let state = store.state
        let mood = auroraMood(for: state.vpnStatus, keepConnection: state.keepConnection, hasError: state.vpnError != nil && !state.isConnected)
        ZStack {
            AuroraBackdrop(mood: mood)
            HStack(alignment: .top, spacing: 0) {
                Spacer(minLength: 0)
                VStack(spacing: 10) {
                    header
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            networkSection(state)
                            routingSection(state)
                            optimizeSection(state)
                            automationSection(state)
                            diagnosticsSection(state)
                        }
                        .padding(.bottom, 36)
                    }
                }
                .frame(maxWidth: isRegular ? 760 : .infinity)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, isRegular ? 24 : 14)
            .padding(.top, 10)
        }
        .onAppear { syncTexts() }
        .sheet(isPresented: $showConfigSheet) {
            ConfigSummarySheet(text: store.currentConfigSummary())
        }
        .confirmationDialog("确定要恢复全部默认设置吗？（订阅 / 收藏 / 历史记录不受影响）", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("恢复默认", role: .destructive) { store.resetDefaults() }
            Button("取消", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            TopBarIconButton(systemName: "chevron.left", label: "返回") {
                presentationMode.wrappedValue.dismiss()
            }
            Text("设置")
                .font(.system(size: 20, weight: .heavy))
                .foregroundColor(CFNewTheme.textPrimary(dark))
            Spacer(minLength: 0)
        }
    }

    private func syncTexts() {
        let s = store.state
        customPortText = "\(s.port)"
        speedLimitText = s.speedLimit > 0 ? String(format: "%.1f", s.speedLimit) : ""
        latencyLimitText = s.latencyLimit > 0 ? String(format: "%.0f", s.latencyLimit) : ""
        customDirectText = s.customDirectRules
        customProxyText = s.customProxyRules
    }

    // MARK: - 网络与代理

    private func networkSection(_ state: AppState) -> some View {
        SettingsSectionCard(title: "网络与代理") {
            VStack(alignment: .leading, spacing: 6) {
                Text("端口模式")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                ForEach(PortMode.allCases, id: \.rawValue) { mode in
                    SelectableRow(
                        title: mode.label,
                        subtitle: mode == .tls443 ? "Cloudflare 标准 HTTPS 端口（TLS 开启）"
                            : (mode == .http80 ? "Cloudflare 标准 HTTP 端口（关闭 TLS；Trojan 不适用）" : "自定义 1–65535 端口，按端口自动判断 TLS"),
                        selected: state.portMode == mode
                    ) {
                        store.setPortMode(mode)
                        customPortText = "\(store.state.port)"
                    }
                }
                if state.portMode == .custom {
                    NumberInputRow(title: "自定义端口", placeholder: "1–65535", text: $customPortText, keyboard: .numberPad) { value in
                        store.setCustomPort(Int(value))
                    }
                }
                Text("当前：\(state.port) 端口 · \(PortPolicy.tlsEnabled(for: state.port, nodeFallbackTls: store.state.selectedNode?.tlsEnabled ?? true) ? "TLS 开启" : "TLS 关闭")")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(CFNewTheme.primary(dark))
                Text(PortPolicy.description(port: state.port))
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
                    .fixedSize(horizontal: false, vertical: true)
                if let node = state.selectedNode,
                   let warn = PortPolicy.nonTlsProtocolWarning(port: state.port, proxyProtocol: node.proxyProtocol, nodeFallbackTls: node.tlsEnabled) {
                    Text("⚠ \(warn)")
                        .font(.system(size: 12))
                        .foregroundColor(CFNewTheme.warning(dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider().background(CFNewTheme.divider(dark))

            VStack(alignment: .leading, spacing: 6) {
                Text("TUN TCP/IP 栈")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                ForEach(TunStack.allCases, id: \.rawValue) { stack in
                    SelectableRow(title: stack.label, subtitle: stack.detail, selected: state.tunStack == stack) {
                        store.setTunStack(stack)
                    }
                }
                Text("提示：iOS 上推荐 gvisor（默认，纯用户态最稳）；mixed / system 仅排查用。")
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
            }

            Divider().background(CFNewTheme.divider(dark))

            VStack(alignment: .leading, spacing: 6) {
                Text("远端 DNS（FakeIP 关闭或 sing-box 自身解析时使用）")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                ForEach(RemoteDnsMode.allCases, id: \.rawValue) { mode in
                    SelectableRow(title: mode.label, subtitle: mode.detail, selected: state.remoteDnsMode == mode) {
                        store.setRemoteDnsMode(mode)
                    }
                }
            }

            Divider().background(CFNewTheme.divider(dark))

            Toggle(isOn: Binding(get: { store.state.useFakeIp }, set: { store.setUseFakeIp($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TUN DNS 使用 FakeIP")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                    Text("境外域名由 dns-fake 本机立即应答（198.18.0.0/15 · fc00::/18），真实域名随连接交给 Worker 解析")
                        .font(.system(size: 11))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: Color.cyan))
        }
    }

    // MARK: - 分流规则

    private func routingSection(_ state: AppState) -> some View {
        SettingsSectionCard(title: "分流规则") {
            ForEach(RoutingPreset.allCases, id: \.rawValue) { preset in
                SelectableRow(title: preset.title, subtitle: preset.summary, selected: state.routingPreset == preset) {
                    store.setRoutingPreset(preset)
                }
            }

            Divider().background(CFNewTheme.divider(dark))

            Text("自定义扩展（可选）")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(CFNewTheme.textPrimary(dark))
            Text("多个条目可用英文逗号或换行分隔；支持单个 IP、CIDR（如 10.0.0.1/24）和域名后缀（如 example.com，含全部子域名）。格式不正确的行会被忽略，不会影响配置生成。")
                .font(.system(size: 11))
                .foregroundColor(CFNewTheme.textSecondary(dark))
                .fixedSize(horizontal: false, vertical: true)

            RuleEditor(title: "额外指定直连的域名或 IP", text: $customDirectText) {
                store.setCustomDirectRules(customDirectText)
            }
            RuleEditor(title: "额外指定走代理的域名或 IP（优先于直连规则）", text: $customProxyText) {
                store.setCustomProxyRules(customProxyText)
            }
        }
    }

    // MARK: - 优选参数

    private func optimizeSection(_ state: AppState) -> some View {
        SettingsSectionCard(title: "优选参数（CFST 引擎）") {
            StepperRow(title: "测速 IP 数量", value: "\(state.testCount)", range: 10...1000, step: 10) {
                store.setTestCount($0)
            }
            StepperRow(title: "单 IP Ping 次数", value: "\(state.pingCount)", range: 1...6, step: 1) {
                store.setPingCount($0)
            }
            StepperRow(title: "Ping 并发数", value: "\(state.maxConcurrentPings)", range: 4...48, step: 4) {
                store.setMaxConcurrentPings($0)
            }

            Divider().background(CFNewTheme.divider(dark))

            Toggle(isOn: Binding(get: { store.state.enableDownloadTest }, set: { store.setEnableDownloadTest($0) })) {
                Text("启用下载测速")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
            }
            .toggleStyle(SwitchToggleStyle(tint: Color.cyan))

            if state.enableDownloadTest {
                StepperRow(title: "下载测速 IP 数", value: "\(state.downloadTestCount)", range: 1...20, step: 1) {
                    store.setDownloadTestCount($0)
                }
                StepperRow(title: "单 IP 测速时长", value: "\(state.downloadDuration) 秒", range: 2...15, step: 1) {
                    store.setDownloadDuration($0)
                }
                Text("默认 \(state.downloadTestCount) 个 × \(state.downloadDuration) 秒")
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
            }

            NumberInputRow(title: "最低速度阈值（MB/s，0=不限）", placeholder: "0", text: $speedLimitText, keyboard: .decimalPad) { value in
                store.setSpeedLimit(value)
            }
            NumberInputRow(title: "延迟上限（ms，0=不限）", placeholder: "0", text: $latencyLimitText, keyboard: .numberPad) { value in
                store.setLatencyLimit(value)
            }

            Divider().background(CFNewTheme.divider(dark))

            if state.probeTarget.runsStage2Probe {
                Toggle(isOn: Binding(get: { store.state.realProbeEnabled }, set: { store.setRealProbeEnabled($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("双阶段真·\(state.probeTarget.displayName) 实测")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(CFNewTheme.textPrimary(dark))
                        Text("快筛前 \(RealProbeSpec.topN) 个候选后，经真实节点测 \(state.probeTarget.displayName) 延迟与下载速度")
                            .font(.system(size: 11))
                            .foregroundColor(CFNewTheme.textSecondary(dark))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: Color.cyan))
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("☁️ Cloudflare 默认 · CF 直连测速")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                    Text("当前只测 Cloudflare 边缘直连延迟与下载速度（最快，不启动临时代理二次探测）。选择下方任一服务即可启用双阶段真·实测。")
                        .font(.system(size: 11))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("测速目标服务（默认 Cloudflare 直连）")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(CFNewTheme.textPrimary(dark))
            ForEach(ProbeTarget.allCases) { target in
                SelectableRow(
                    title: target.settingsTitle,
                    subtitle: target.subtitleText,
                    selected: state.probeTarget == target
                ) {
                    store.setProbeTarget(target)
                }
            }
        }
    }

    // MARK: - 自动优选

    private func automationSection(_ state: AppState) -> some View {
        SettingsSectionCard(title: "自动优选") {
            Toggle(isOn: Binding(get: { store.state.periodicEnabled }, set: { store.setPeriodicEnabled($0) })) {
                Text("定时后台优选")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
            }
            .toggleStyle(SwitchToggleStyle(tint: Color.cyan))

            if state.periodicEnabled {
                StepperRow(title: "优选间隔", value: state.autoOptimizeMinutes == 0 ? "关闭" : "\(state.autoOptimizeMinutes) 分钟", range: 0...720, step: state.autoOptimizeMinutes >= 120 ? 30 : 5) {
                    store.setAutoOptimizeMinutes($0)
                }
                Text(state.autoOptimizeMinutes == 0 ? "间隔为 0，等同于关闭" : "每 \(state.autoOptimizeMinutes) 分钟自动优选一次")
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
            }

            Toggle(isOn: Binding(get: { store.state.autoOnNetworkChange }, set: { store.setAutoOnNetworkChange($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("切换网络时自动优选")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                    Text("WiFi ↔ 移动数据 等网络切换后自动重新优选（2.5s 去抖）")
                        .font(.system(size: 11))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: Color.cyan))
        }
    }

    // MARK: - 内核与排查

    private func diagnosticsSection(_ state: AppState) -> some View {
        SettingsSectionCard(title: "内核与排查") {
            HStack {
                Text("sing-box 内核")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                Spacer()
                Text("Libbox 1.14.11")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(CFNewTheme.primary(dark))
            }
            HStack {
                Text("iOS 最低版本")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                Spacer()
                Text("iOS 15.0+ · iPhone / iPad")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
            }
            Text("已连接时后台测速由隧道扩展进程完成（扩展自己的 socket 绕过其 TUN 直连物理网络）；切换 IP 为热重载，不中断代理服务。")
                .font(.system(size: 11))
                .foregroundColor(CFNewTheme.textSecondary(dark))
                .fixedSize(horizontal: false, vertical: true)

            Button {
                showConfigSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                    Text("查看当前生效配置（已脱敏）")
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .cfnewGlassButton(tint: CFNewTheme.primary(dark))

            Button {
                showResetConfirm = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 14, weight: .semibold))
                    Text("恢复默认设置")
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            .cfnewGlassButton(tint: CFNewTheme.errorColor(dark))
        }
    }
}

// MARK: - 设置行组件

private struct StepperRow: View {
    let title: String
    let value: String
    let range: ClosedRange<Int>
    let step: Int
    let onChange: (Int) -> Void

    var body: some View {
        let current = Int(value.filter { $0.isNumber }) ?? range.lowerBound
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(CFNewTheme.textPrimary(dark))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundColor(CFNewTheme.primary(dark))
            Stepper("", onIncrement: {
                let next = min(range.upperBound, current + step)
                if next != current { onChange(next) }
            }, onDecrement: {
                let next = max(range.lowerBound, current - step)
                if next != current { onChange(next) }
            })
            .labelsHidden()
        }
    }

    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { colorScheme == .dark }
}

private struct NumberInputRow: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    let keyboard: UIKeyboardType
    let onCommit: (Double) -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(CFNewTheme.textPrimary(dark))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            TextField(placeholder, text: $text)
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(CFNewTheme.textPrimary(dark))
                .multilineTextAlignment(.trailing)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .frame(width: 96)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(CFNewTheme.fieldFill(dark))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(CFNewTheme.fieldStroke(dark), lineWidth: 0.8)
                )
                .onSubmit {
                    if let value = Double(text.trimmingCharacters(in: .whitespaces)) {
                        onCommit(value)
                    } else if text.trimmingCharacters(in: .whitespaces).isEmpty {
                        onCommit(0)
                    }
                }
        }
    }
}

private struct RuleEditor: View {
    let title: String
    @Binding var text: String
    let onCommit: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(CFNewTheme.textSecondary(dark))
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text("例如：example.com, 10.0.0.0/24")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(CFNewTheme.textTertiary(dark))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                }
                TextEditor(text: $text)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                    .frame(minHeight: 70, maxHeight: 110)
                    .padding(4)
                    .background(Color.clear)
            }
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(CFNewTheme.fieldFill(dark))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(CFNewTheme.fieldStroke(dark), lineWidth: 0.8)
            )
            HStack {
                Spacer()
                Button("应用规则") {
                    onCommit()
                }
                .cfnewGlassPill(tint: Color.cyan.opacity(0.24))
            }
        }
    }
}

// MARK: - 脱敏配置摘要 sheet

private struct ConfigSummarySheet: View {
    let text: String
    @Environment(\.presentationMode) private var presentationMode
    @State private var copied = false

    var body: some View {
        ZStack {
            Color(hex: 0x0B1220).ignoresSafeArea()
            VStack(spacing: 10) {
                HStack {
                    Text("当前生效配置（已脱敏）")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = text
                        copied = true
                    } label: {
                        Text(copied ? "已复制" : "复制")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    .cfnewGlassPill(tint: Color.cyan.opacity(0.24))
                    Button {
                        presentationMode.wrappedValue.dismiss()
                    } label: {
                        Text("关闭")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                    }
                    .cfnewGlassPill()
                }
                ScrollView {
                    Text(text)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .textSelection(.enabled)
                }
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                )
            }
            .padding(16)
        }
        // 该页是固定的深色控制台（深海军蓝底 + 白字），强制深色外观让玻璃胶囊也走深色版
        .environment(\.colorScheme, .dark)
    }
}
