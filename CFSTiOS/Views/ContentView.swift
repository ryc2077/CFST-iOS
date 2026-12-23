import SwiftUI

@available(iOS 16.0, *)
struct ContentView: View {
    @EnvironmentObject private var vm: SpeedTestViewModel
    @State private var showSettings = false
    @State private var showHistory = false
    @State private var shareURL: URL?
    @State private var showShareSheet = false
    @Namespace private var glassNamespace

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientGlassBackground()

                VStack(spacing: 12) {
                    statusCard
                    controlBar
                    if vm.isDomainProbeActive {
                        probeBanner
                    }
                    resultToolbar
                    if !vm.results.isEmpty {
                        resultCountryFilterBar
                    }
                    resultList
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
            }
            .navigationTitle("CFST 测速")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack(spacing: 6) {
                        badgeView(
                            text: vm.ipMode.title,
                            color: modeTint(vm.ipMode)
                        )
                        if !vm.targetCountryCode.isEmpty {
                            badgeView(
                                text: vm.targetCountryOption.displayLabel,
                                color: .teal
                            )
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            showHistory = true
                        } label: {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        .accessibilityLabel("历史记录")

                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .accessibilityLabel("设置")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(vm)
            }
            .sheet(isPresented: $showHistory) {
                HistoryView()
                    .environmentObject(vm)
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = shareURL {
                    ActivityViewController(items: [url])
                }
            }
            .overlay(alignment: .bottom) {
                if let toast = vm.toastMessage {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .cfstGlassPill(tint: Color.black.opacity(0.35), interactive: false)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .animation(.easeInOut(duration: 0.2), value: vm.toastMessage)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 顶部状态卡（Liquid Glass 主卡片 + 最佳 IP 玻璃胶囊）

    private var statusCard: some View {
        GlassGroup(spacing: 10) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center, spacing: 8) {
                    Text(vm.statusMessage)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(vm.ipMode.title)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .foregroundStyle(.white)
                        .cfstGlassPill(tint: modeTint(vm.ipMode).opacity(0.42), interactive: false)
                }

                Text(vm.currentIp.isEmpty ? "目标节点：—" : "当前：\(vm.currentIp)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    bestIpPill
                    Spacer(minLength: 0)
                }

                ProgressView(value: vm.progressFraction)
                    .progressViewStyle(.linear)
                    .tint(vm.isTesting ? .cyan : .green)
            }
            .padding(16)
            .cfstGlassCard(cornerRadius: 24, tint: vm.isTesting ? Color.cyan.opacity(0.18) : .clear, interactive: false)
        }
    }

    @ViewBuilder
    private var bestIpPill: some View {
        if let best = vm.filteredResults.first {
            HStack(spacing: 4) {
                Text("🏆")
                    .font(.caption)
                Text(best.countryFlag)
                    .font(.caption)
                Text(best.ipAddress)
                    .font(.caption2.weight(.semibold).monospaced())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(.white)
            .cfstGlassPill(tint: Color.cyan.opacity(0.32), interactive: false)
            .cfstGlassID("best-ip", in: glassNamespace)
        } else {
            Text("🏆 最佳 IP")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(.white.opacity(0.75))
                .cfstGlassPill(tint: .clear, interactive: false)
                .cfstGlassID("best-ip-empty", in: glassNamespace)
        }
    }

    // MARK: - 网络模式一键切换（IPv4 / IPv6 / 双栈）

    private var ipModeSelector: some View {
        GlassGroup(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(IPMode.allCases, id: \.rawValue) { mode in
                    ipModeButton(mode)
                }
            }
        }
    }

    /// 原生液态玻璃按钮（选中的用 glassProminent 着色，其他用 glass）。
    /// 不在 Button label 里再嵌 `.glassEffect(.interactive())`，否则 iOS 26 上点击会被内层玻璃手势吃掉。
    @ViewBuilder
    private func ipModeButton(_ mode: IPMode) -> some View {
        let isSelected = vm.ipMode == mode
        let button = Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                vm.ipMode = mode
            }
        } label: {
            Text(mode.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .contentShape(Capsule())
        }
        .disabled(vm.isTesting)
        .accessibilityLabel("网络模式 \(mode.title)")

        if isSelected {
            button.cfstProminentButton(tint: modeTint(mode))
        } else {
            button.cfstGlassButton(tint: .white)
        }
    }

    private func modeTint(_ mode: IPMode) -> Color {
        switch mode {
        case .ipv4: return .cyan
        case .ipv6: return .purple
        case .dualStack: return .teal
        }
    }

    // MARK: - 主控栏（开始/停止 + 国家预筛 + 复制最佳 + 清空）

    private var controlBar: some View {
        VStack(spacing: 10) {
            GlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        if vm.isTesting {
                            vm.stopSpeedTest()
                        } else {
                            vm.startSpeedTest()
                        }
                    } label: {
                        Label(
                            vm.isTesting ? "停止测速" : "开始测速",
                            systemImage: vm.isTesting ? "stop.fill" : "play.fill"
                        )
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .cfstProminentButton(tint: vm.isTesting ? .red : .cyan)

                    // 测速目标国家快捷选择器（默认“不限国家”）
                    Menu {
                        Picker("测速目标国家", selection: $vm.targetCountryCode) {
                            ForEach(ColoCountryMapper.selectableCountries) { option in
                                Text(option.displayLabel).tag(option.code)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(vm.targetCountryOption.flag)
                            Text(vm.targetCountryCode.isEmpty ? "不限国家" : vm.targetCountryOption.name)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .foregroundStyle(.white)
                        .cfstGlassPill(interactive: false)
                        .contentShape(Capsule())
                    }
                    .disabled(vm.isTesting)
                }
            }

            ipModeSelector

            GlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        vm.copyBestIp()
                    } label: {
                        Label("复制最佳", systemImage: "doc.on.doc")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .cfstGlassButton(tint: .white)
                    .disabled(vm.filteredResults.isEmpty)

                    Button {
                        vm.clearResults()
                    } label: {
                        Label("清空结果", systemImage: "trash")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .cfstGlassButton(tint: .white)
                    .disabled(vm.results.isEmpty || vm.isTesting)
                }
            }
        }
    }

    // MARK: - 穿透校验状态提示条

    private var probeBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: vm.isWsProbeActive ? "bolt.shield.fill" : "checkmark.shield.fill")
                .foregroundStyle(vm.isWsProbeActive ? Color.purple : Color.cyan)
            Text(
                vm.isWsProbeActive
                    ? "专属通道穿透校验已开启（\(DomainProber.cleanDomain(vm.targetDomain))）"
                    : "自定义域名连通性校验已开启（\(DomainProber.cleanDomain(vm.targetDomain))）"
            )
            .font(.caption)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(.white.opacity(0.92))
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .cfstGlassPill(tint: (vm.isWsProbeActive ? Color.purple : Color.cyan).opacity(0.22), interactive: false)
    }

    // MARK: - 结果区排序与导出工具条

    private var resultToolbar: some View {
        HStack(spacing: 8) {
            Text("结果 \(vm.filteredResults.count)/\(vm.results.count)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))

            Spacer()

            Button {
                vm.toggleSort()
            } label: {
                Label(
                    vm.sortByLatency ? "延迟优先" : "速度优先",
                    systemImage: "arrow.up.arrow.down"
                )
                .font(.caption.weight(.semibold))
            }
            .cfstGlassButton(tint: .white)
            .controlSize(.small)

            Button {
                if let url = vm.exportCsvFile() {
                    shareURL = url
                    showShareSheet = true
                }
            } label: {
                Label("导出 CSV", systemImage: "square.and.arrow.up")
                    .font(.caption.weight(.semibold))
            }
            .cfstGlassButton(tint: .white)
            .controlSize(.small)
            .disabled(vm.filteredResults.isEmpty)
        }
    }

    // MARK: - 结果页国家筛选芯片栏（保留“不限国家”选项）

    private var resultCountryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    countryChip(
                        id: "any",
                        label: "🌐 不限国家 (\(vm.results.count))",
                        isSelected: vm.resultFilterCountryCode.isEmpty
                    ) {
                        vm.resultFilterCountryCode = CountryFilterOption.anyCode
                    }

                    ForEach(vm.availableResultCountries, id: \.option.code) { entry in
                        countryChip(
                            id: entry.option.code,
                            label: "\(entry.option.flag) \(entry.option.name) (\(entry.count))",
                            isSelected: vm.resultFilterCountryCode == entry.option.code
                        ) {
                            vm.resultFilterCountryCode = entry.option.code
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// 结果页国家筛选芯片：使用原生玻璃按钮样式，不再把交互式玻璃嵌进 plain Button。
    @ViewBuilder
    private func countryChip(id: String, label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let chip = Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                action()
            }
        } label: {
            Text(label)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .controlSize(.small)
        .accessibilityIdentifier("country-chip-" + id)

        if isSelected {
            chip.cfstProminentButton(tint: .cyan)
        } else {
            chip.cfstGlassButton(tint: .white)
        }
    }

    // MARK: - 结果列表

    private var resultList: some View {
        Group {
            if vm.filteredResults.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: vm.isTesting ? "antenna.radiowaves.left.and.right" : "speedometer")
                        .font(.system(size: 38))
                        .foregroundStyle(.white.opacity(0.55))
                    Text(vm.isTesting ? "正在探测可用节点..." : (vm.results.isEmpty ? "暂无测速结果" : "当前国家筛选下无匹配节点"))
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.72))
                    if !vm.results.isEmpty && !vm.resultFilterCountryCode.isEmpty {
                        Button("显示全部（不限国家）") {
                            vm.resultFilterCountryCode = CountryFilterOption.anyCode
                        }
                        .cfstGlassButton(tint: .white)
                        .controlSize(.small)
                        .font(.caption.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 40)
            } else {
                ScrollView {
                    GlassGroup(spacing: 10) {
                        LazyVStack(spacing: 10) {
                            ForEach(Array(vm.filteredResults.enumerated()), id: \.element.id) { index, item in
                                ResultRowView(rank: index + 1, result: item) {
                                    vm.copyIp(item.ipAddress)
                                }
                            }
                        }
                        .padding(.bottom, 20)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func badgeView(text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .foregroundStyle(.white)
            .cfstGlassPill(tint: color.opacity(0.35), interactive: false)
            // iOS 26 导航栏会给左侧项套一层玻璃，这里强制按单行理想宽度撑开水平胶囊，
            // 避免 "IPv4" 被挤成窄圆圈后折行成 "IPv" / "4"。
            .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - 单条结果卡片（玻璃卡片 + 玻璃排名/机房徽标）

@available(iOS 16.0, *)
struct ResultRowView: View {
    let rank: Int
    let result: SpeedTestResult
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text("#\(rank)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(rank <= 3 ? Color.white : Color.white.opacity(0.8))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .cfstGlassPill(tint: rank <= 3 ? Color.cyan.opacity(0.45) : .clear, interactive: false)

                    Spacer(minLength: 4)

                    // 国旗 + 机房地区码徽标
                    HStack(spacing: 4) {
                        Text(result.countryFlag)
                            .font(.subheadline)
                        Text(result.regionCode.isEmpty ? "N/A" : result.regionCode)
                            .font(.caption.weight(.semibold).monospaced())
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .cfstGlassPill(tint: .clear, interactive: false)
                }

                // IPv4 / IPv6 整行完整显示（长 IPv6 自动缩放，不截断）
                Text(result.ipAddress)
                    .font(.subheadline.weight(.semibold).monospaced())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(alignment: .top) {
                    metricItem(
                        title: "延迟",
                        value: String(format: "%.1f ms", result.avgLatency),
                        color: latencyColor(result.avgLatency)
                    )
                    Spacer()
                    metricItem(
                        title: "下载速度",
                        value: String(format: "%.2f MB/s", result.downloadSpeed),
                        color: speedColor(result.downloadSpeed)
                    )
                    Spacer()
                    metricItem(
                        title: "丢包率",
                        value: String(format: "%.0f%%", result.packetLoss),
                        color: result.packetLoss == 0 ? .green : .orange
                    )
                    Spacer()
                    metricItem(
                        title: "国家/地区",
                        value: "\(result.countryFlag) \(result.countryName)",
                        color: .white.opacity(0.85)
                    )
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 卡片作为 Button 的背景：保持非交互玻璃 + 显式 contentShape，整张卡片都能点。
            .cfstGlassCard(cornerRadius: 18, interactive: false)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func metricItem(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.62))
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }

    private func latencyColor(_ ms: Double) -> Color {
        if ms < 120 { return .green }
        if ms < 220 { return .orange }
        return .red
    }

    private func speedColor(_ speed: Double) -> Color {
        if speed >= 10 { return .green }
        if speed >= 3 { return .cyan }
        return .white
    }
}

// MARK: - iOS 分享弹窗包装器（用于 CSV 导出）

@available(iOS 16.0, *)
struct ActivityViewController: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
