import SwiftUI
import UIKit

/// 设置页面：每张设置卡片都是 Liquid Glass 玻璃卡片（iOS 26+ 原生玻璃，iOS 16–25 毛玻璃）
@available(iOS 16.0, *)
struct SettingsView: View {
    @EnvironmentObject private var vm: SpeedTestViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var showSegmentPicker = false
    @Namespace private var glassNamespace

    private var isRegularWidth: Bool { horizontalSizeClass == .regular }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientGlassBackground()

                ScrollView {
                    GlassGroup(spacing: 16) {
                        VStack(spacing: 16) {
                            pingSection
                            downloadSection
                            ipPoolSection
                        }
                        .padding(.horizontal, isRegularWidth ? 24 : 16)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                        .frame(maxWidth: isRegularWidth ? 760 : .infinity)
                        .frame(maxWidth: .infinity)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("恢复默认") {
                        vm.resetDefaults()
                    }
                    .foregroundStyle(.orange)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showSegmentPicker) {
                SegmentPickerView()
                    .environmentObject(vm)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 卡片 1：Ping 探测参数

    private var pingSection: some View {
        sectionCard(title: "Ping 探测参数") {
            counterRow(title: "测速 IP 数量", value: "\(vm.testCount)") {
                Stepper("", value: $vm.testCount, in: 10...500, step: 10)
                    .labelsHidden()
            }
            counterRow(title: "单 IP Ping 次数", value: "\(vm.pingCount)") {
                Stepper("", value: $vm.pingCount, in: 1...10)
                    .labelsHidden()
            }
            counterRow(title: "Ping 并发数", value: "\(vm.maxConcurrentPings)") {
                Stepper("", value: $vm.maxConcurrentPings, in: 1...100)
                    .labelsHidden()
            }
            glassTextFieldRow(title: "延迟上限 (ms，0 为不限)", placeholder: "0", text: Binding(
                get: { vm.latencyLimit == 0 ? "" : String(format: "%g", vm.latencyLimit) },
                set: { vm.latencyLimit = Double($0) ?? 0 }
            ), keyboard: .decimalPad)
        }
    }

    // MARK: - 卡片 2：下载策略与阈值

    private var downloadSection: some View {
        sectionCard(title: "下载策略与阈值", footer: "提示：使用移动数据网络执行下载测速可能消耗数百 MB 流量。") {
            Toggle("启用下载测速", isOn: $vm.enableDownloadTest)
                .font(.subheadline)
                .foregroundStyle(.white)
                .tint(.cyan)

            if vm.enableDownloadTest {
                Divider().overlay(Color.white.opacity(0.12))

                counterRow(title: "下载测速 IP 数", value: "\(vm.downloadTestCount)") {
                    Stepper("", value: $vm.downloadTestCount, in: 1...50)
                        .labelsHidden()
                }
                counterRow(title: "单 IP 测速时长", value: "\(vm.downloadDuration) 秒") {
                    Stepper("", value: $vm.downloadDuration, in: 3...30)
                        .labelsHidden()
                }
                glassTextFieldRow(title: "最低速度阈值 (MB/s)", placeholder: "0", text: Binding(
                    get: { vm.speedLimit == 0 ? "" : String(format: "%g", vm.speedLimit) },
                    set: { vm.speedLimit = Double($0) ?? 0 }
                ), keyboard: .decimalPad)
            }
        }
    }

    // MARK: - 卡片 3：IP 池、国家筛选与穿透校验

    private var ipPoolSection: some View {
        sectionCard(
            title: "IP 地址池与网络管理",
            footer: "选择特定国家后，测速会在 Ping 后自动识别机房代码并仅保留对应国家节点；默认选择「🌐 不限国家」。"
        ) {
            // 目标国家筛选（保留“不限国家”选项）
            HStack(spacing: 10) {
                Text("测速国家筛选")
                    .font(.subheadline)
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Picker("测速国家筛选", selection: $vm.targetCountryCode) {
                    ForEach(ColoCountryMapper.selectableCountries) { option in
                        Text(option.displayLabel).tag(option.code)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(.cyan)
            }

            Divider().overlay(Color.white.opacity(0.12))

            VStack(alignment: .leading, spacing: 8) {
                Text("网络协议模式")
                    .font(.subheadline)
                    .foregroundStyle(.white)
                Picker("网络协议模式", selection: $vm.ipMode) {
                    ForEach(IPMode.allCases, id: \.rawValue) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(vm.ipMode.detail)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
            }

            Divider().overlay(Color.white.opacity(0.12))

            glassTextFieldRow(title: "测速端口（默认 443）", placeholder: "443", text: Binding(
                get: { "\(vm.port)" },
                set: {
                    if let value = Int($0), (1...65535).contains(value) {
                        vm.port = value
                    }
                }
            ), keyboard: .numberPad)

            Divider().overlay(Color.white.opacity(0.12))

            Toggle("启用定向网段测速", isOn: $vm.useSpecifiedIpSegments)
                .font(.subheadline)
                .foregroundStyle(.white)
                .tint(.cyan)

            if vm.useSpecifiedIpSegments {
                Button {
                    showSegmentPicker = true
                } label: {
                    HStack {
                        Text("选择指定网段")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                        Spacer()
                        Text("已选 \(vm.selectedSpecifiedIpSegments.count) / \(vm.availableIpSegments.count)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .cfstGlassPill(interactive: false)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Button {
                vm.updateOfficialIpRanges()
            } label: {
                HStack(spacing: 8) {
                    if vm.isUpdatingIpList {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(vm.isUpdatingIpList ? "正在更新官方 IP 段..." : "从 Cloudflare 官方更新 IP 段")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
            }
            .cfstProminentButton(tint: .cyan)
            .disabled(vm.isUpdatingIpList)

            Text("当前列表：\(vm.lastIpUpdateText)")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.65))

            Divider().overlay(Color.white.opacity(0.12))

            Toggle("目标域名 / 专属通道穿透校验", isOn: $vm.enableTargetProbe)
                .font(.subheadline)
                .foregroundStyle(.white)
                .tint(.cyan)

            if vm.enableTargetProbe {
                glassTextFieldRow(title: "目标域名 / SNI（如 example.com）", placeholder: "example.com", text: $vm.targetDomain, keyboard: .URL, autocapitalize: false)

                glassTextFieldRow(title: "专属通道路径（可选，如 /ws）", placeholder: "/ws", text: $vm.targetWsPath, keyboard: .default, autocapitalize: false)

                Text(
                    vm.targetWsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? "当前模式：HTTPS + SNI 网页连通性校验"
                        : "当前模式：⚡ WebSocket 专属通道穿透校验"
                )
                .font(.caption)
                .foregroundStyle(
                    vm.targetWsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? Color.cyan : Color.purple
                )
            }
        }
    }

    // MARK: - Building blocks

    private func sectionCard<Content: View>(title: String, footer: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.78))
                .padding(.horizontal, 6)

            VStack(alignment: .leading, spacing: 14) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cfstGlassCard(cornerRadius: 22, interactive: false)

            if let footer = footer {
                Text(footer)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, 6)
            }
        }
    }

    private func counterRow<Control: View>(title: String, value: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
            control()
        }
    }

    private func glassTextFieldRow(
        title: String,
        placeholder: String,
        text: Binding<String>,
        keyboard: UIKeyboardType,
        autocapitalize: Bool = true
    ) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer(minLength: 8)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled(!autocapitalize)
                .textInputAutocapitalization(autocapitalize ? .sentences : .never)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 132)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .cfstGlassPill(interactive: false)
                .contentShape(Capsule())
        }
    }
}

/// 指定网段多选视图（Liquid Glass 行卡片）
@available(iOS 16.0, *)
struct SegmentPickerView: View {
    @EnvironmentObject private var vm: SpeedTestViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientGlassBackground()

                ScrollView {
                    GlassGroup(spacing: 8) {
                        LazyVStack(spacing: 8) {
                            ForEach(vm.availableIpSegments, id: \.self) { segment in
                                segmentRow(segment)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
            .navigationTitle("选择网段 (\(vm.selectedSpecifiedIpSegments.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("清空") {
                        vm.selectedSpecifiedIpSegments.removeAll()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func segmentRow(_ segment: String) -> some View {
        let isSelected = vm.selectedSpecifiedIpSegments.contains(segment)
        return Button {
            if isSelected {
                vm.selectedSpecifiedIpSegments.remove(segment)
            } else {
                vm.selectedSpecifiedIpSegments.insert(segment)
            }
        } label: {
            HStack(spacing: 8) {
                Text(segment)
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.white)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.cyan)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cfstGlassCard(cornerRadius: 14, tint: isSelected ? Color.cyan.opacity(0.22) : .clear, interactive: false)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
