import SwiftUI

/// 手风琴折叠式历史记录中心（原地展开，每条结果显示国旗与 Colo）
struct HistoryView: View {
    @EnvironmentObject private var vm: SpeedTestViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var expandedBatchIDs: Set<UUID> = []

    var body: some View {
        NavigationStack {
            Group {
                if vm.historyBatches.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock")
                            .font(.system(size: 38))
                            .foregroundStyle(.secondary.opacity(0.6))
                        Text("暂无历史测速记录")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
                } else {
                    List {
                        ForEach(vm.historyBatches) { batch in
                            DisclosureGroup(
                                isExpanded: Binding(
                                    get: { expandedBatchIDs.contains(batch.id) },
                                    set: { isOpen in
                                        if isOpen {
                                            expandedBatchIDs.insert(batch.id)
                                        } else {
                                            expandedBatchIDs.remove(batch.id)
                                        }
                                    }
                                )
                            ) {
                                ForEach(batch.results) { item in
                                    Button {
                                        vm.copyIp(item.ipAddress)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text(item.countryFlag)
                                                .font(.body)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.ipAddress)
                                                    .font(.subheadline.monospaced())
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text("\(item.regionCode) · \(item.countryName)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            VStack(alignment: .trailing, spacing: 2) {
                                                Text(String(format: "%.2f MB/s", item.downloadSpeed))
                                                    .font(.caption.weight(.semibold).monospacedDigit())
                                                    .foregroundStyle(.blue)
                                                Text(String(format: "%.1f ms", item.avgLatency))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(.vertical, 2)
                                    }
                                    .buttonStyle(.plain)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(batch.formattedDate)
                                        .font(.subheadline.weight(.semibold))
                                    if let best = batch.bestResult {
                                        Text("共 \(batch.results.count) 个 · 最佳 \(best.countryFlag) \(best.ipAddress) (\(String(format: "%.2f MB/s", best.downloadSpeed)))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    vm.deleteHistoryBatch(batch)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("历史记录")
            .navigationBarTitleDisplayMode(.inline)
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
    }
}
