import SwiftUI

/// 手风琴折叠式历史记录中心（Liquid Glass 玻璃卡片 + 原地展开）
@available(iOS 16.0, *)
struct HistoryView: View {
    @EnvironmentObject private var vm: SpeedTestViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var expandedBatchIDs: Set<UUID> = []
    @Namespace private var glassNamespace

    private var isRegularWidth: Bool { horizontalSizeClass == .regular }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientGlassBackground()

                if vm.historyBatches.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock")
                            .font(.system(size: 38))
                            .foregroundStyle(.white.opacity(0.55))
                        Text("暂无历史测速记录")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        GlassGroup(spacing: 12) {
                            LazyVStack(spacing: 12) {
                                ForEach(vm.historyBatches) { batch in
                                    batchCard(batch)
                                }
                            }
                            .padding(.horizontal, isRegularWidth ? 24 : 16)
                            .padding(.top, 8)
                            .padding(.bottom, 28)
                            .frame(maxWidth: isRegularWidth ? 860 : .infinity)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle("历史记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !vm.historyBatches.isEmpty {
                        Button("清空", role: .destructive) {
                            vm.clearHistory()
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - 单个历史批次玻璃卡片

    private func batchCard(_ batch: HistoryBatch) -> some View {
        let isExpanded = expandedBatchIDs.contains(batch.id)
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    if isExpanded {
                        expandedBatchIDs.remove(batch.id)
                    } else {
                        expandedBatchIDs.insert(batch.id)
                    }
                }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(batch.formattedDate)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        if let best = batch.bestResult {
                            Text("共 \(batch.results.count) 个 · 最佳 \(best.countryFlag) \(best.ipAddress) (\(String(format: "%.2f MB/s", best.downloadSpeed)))")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.7))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                    }
                    Spacer(minLength: 6)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(width: 26, height: 26)
                        .cfstGlassCircle(tint: Color.cyan.opacity(0.25), interactive: false)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider().overlay(Color.white.opacity(0.12))

                VStack(spacing: 8) {
                    ForEach(batch.results) { item in
                        historyResultRow(item)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 卡片内部有手风琴按钮和结果行：保持非交互玻璃，避免内层手势抢走点击。
        .cfstGlassCard(cornerRadius: 20, interactive: false)
        .cfstGlassID("batch-\(batch.id.uuidString)", in: glassNamespace)
        .contextMenu {
            Button(role: .destructive) {
                vm.deleteHistoryBatch(batch)
            } label: {
                Label("删除该批次", systemImage: "trash")
            }
        }
    }

    private func historyResultRow(_ item: SpeedTestResult) -> some View {
        Button {
            vm.copyIp(item.ipAddress)
        } label: {
            HStack(spacing: 8) {
                Text(item.countryFlag)
                    .font(.body)
                    .padding(6)
                    .cfstGlassCircle(tint: .clear, interactive: false)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.ipAddress)
                        .font(.subheadline.monospaced())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("\(item.regionCode) · \(item.countryName)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(String(format: "%.2f MB/s", item.downloadSpeed))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.cyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .cfstGlassPill(tint: Color.cyan.opacity(0.22), interactive: false)
                    Text(String(format: "%.1f ms", item.avgLatency))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cfstGlassCard(cornerRadius: 14, interactive: false)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                vm.copyIp(item.ipAddress)
            } label: {
                Label("复制 IP", systemImage: "doc.on.doc")
            }
        }
    }
}
