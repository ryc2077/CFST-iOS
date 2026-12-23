import SwiftUI

/// 设置页面：三张高内聚卡片（Ping 探测参数、下载策略与阈值、IP 池与网络管理）
struct SettingsView: View {
    @EnvironmentObject private var vm: SpeedTestViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showSegmentPicker = false

    var body: some View {
        NavigationStack {
            Form {
                // 卡片 1：Ping 探测参数
                Section {
                    Stepper("测速 IP 数量：\(vm.testCount)", value: $vm.testCount, in: 10...500, step: 10)
                    Stepper("单 IP Ping 次数：\(vm.pingCount)", value: $vm.pingCount, in: 1...10)
                    Stepper("Ping 并发数：\(vm.maxConcurrentPings)", value: $vm.maxConcurrentPings, in: 1...32)

                    HStack {
                        Text("延迟上限 (ms，0 为不限)")
                        Spacer()
                        TextField("0", value: $vm.latencyLimit, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }
                } header: {
                    Text("Ping 探测参数")
                }

                // 卡片 2：下载策略与阈值
                Section {
                    Toggle("启用下载测速", isOn: $vm.enableDownloadTest)
                    if vm.enableDownloadTest {
                        Stepper("下载测速 IP 数：\(vm.downloadTestCount)", value: $vm.downloadTestCount, in: 1...50)
                        Stepper("单 IP 测速时长：\(vm.downloadDuration) 秒", value: $vm.downloadDuration, in: 3...30)

                        HStack {
                            Text("最低速度阈值 (MB/s)")
                            Spacer()
                            TextField("0", value: $vm.speedLimit, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 80)
                        }
                    }
                } header: {
                    Text("下载策略与阈值")
                } footer: {
                    Text("提示：使用移动数据网络执行下载测速可能消耗数百 MB 流量。")
                }

                // 卡片 3：IP 池、国家筛选与穿透校验
                Section {
                    // 目标国家筛选（保留“不限国家”选项）
                    Picker("测速国家筛选", selection: $vm.targetCountryCode) {
                        ForEach(ColoCountryMapper.selectableCountries) { option in
                            Text(option.displayLabel).tag(option.code)
                        }
                    }

                    Toggle("使用 IPv6 网段", isOn: $vm.useIpv6)

                    Toggle("启用定向网段测速", isOn: $vm.useSpecifiedIpSegments)
                    if vm.useSpecifiedIpSegments {
                        Button {
                            showSegmentPicker = true
                        } label: {
                            HStack {
                                Text("选择指定网段")
                                Spacer()
                                Text("已选 \(vm.selectedSpecifiedIpSegments.count) / \(vm.availableIpSegments.count)")
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }

                    Button {
                        vm.updateOfficialIpRanges()
                    } label: {
                        HStack {
                            Label(
                                vm.isUpdatingIpList ? "正在更新官方 IP 段..." : "从 Cloudflare 官方更新 IP 段",
                                systemImage: "arrow.triangle.2.circlepath"
                            )
                            Spacer()
                            if vm.isUpdatingIpList {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(vm.isUpdatingIpList)

                    Text("当前列表：\(vm.lastIpUpdateText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Toggle("目标域名 / 专属通道穿透校验", isOn: $vm.enableTargetProbe)
                    if vm.enableTargetProbe {
                        TextField("目标域名 / SNI（如 example.com）", text: $vm.targetDomain)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)

                        TextField("专属通道路径（可选，如 /ws）", text: $vm.targetWsPath)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        Text(
                            vm.targetWsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? "当前模式：HTTPS + SNI 网页连通性校验"
                                : "当前模式：⚡ WebSocket 专属通道穿透校验"
                        )
                        .font(.caption)
                        .foregroundStyle(
                            vm.targetWsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? .blue : .purple
                        )
                    }
                } header: {
                    Text("IP 地址池与网络管理")
                } footer: {
                    Text("选择特定国家后，测速会在 Ping 后自动识别机房代码并仅保留对应国家节点；默认选择「🌐 不限国家」。")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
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
    }
}

/// 指定网段多选视图
struct SegmentPickerView: View {
    @EnvironmentObject private var vm: SpeedTestViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(vm.availableIpSegments, id: \.self) { segment in
                Button {
                    if vm.selectedSpecifiedIpSegments.contains(segment) {
                        vm.selectedSpecifiedIpSegments.remove(segment)
                    } else {
                        vm.selectedSpecifiedIpSegments.insert(segment)
                    }
                } label: {
                    HStack {
                        Text(segment)
                            .font(.subheadline.monospaced())
                            .foregroundStyle(.primary)
                        Spacer()
                        if vm.selectedSpecifiedIpSegments.contains(segment) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.blue)
                        }
                    }
                }
            }
            .navigationTitle("选择网段 (\(vm.selectedSpecifiedIpSegments.count))")
            .navigationBarTitleDisplayMode(.inline)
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
    }
}
