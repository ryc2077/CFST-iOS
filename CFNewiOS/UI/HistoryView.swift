import SwiftUI

/// 切换记录 + ⭐ 收藏（分段标签：切换历史 | 收藏）——对应 Android HistoryScreen v1.0.13。
struct HistoryView: View {

    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.presentationMode) private var presentationMode

    @State private var selectedTab = 0
    @State private var showClearConfirm = false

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
                    header(state)
                    tabPicker(state)
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 10) {
                            if selectedTab == 0 {
                                historyList(state)
                            } else {
                                favoritesList(state)
                            }
                        }
                        .padding(.bottom, 30)
                    }
                }
                .frame(maxWidth: isRegular ? 860 : .infinity)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, isRegular ? 24 : 14)
            .padding(.top, 10)
        }
        .confirmationDialog(
            selectedTab == 0
                ? "确定要清空全部 \(state.switchHistory.count) 条 IP 切换记录吗？"
                : "确定要清空全部 \(state.favoriteIps.count) 个收藏 IP 吗？",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("清空", role: .destructive) {
                if selectedTab == 0 {
                    store.clearHistory()
                } else {
                    store.clearFavorites()
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - 顶栏

    private func header(_ state: AppState) -> some View {
        HStack(spacing: 10) {
            TopBarIconButton(systemName: "chevron.left", label: "返回") {
                presentationMode.wrappedValue.dismiss()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("切换记录")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                Text("共 \(state.switchHistory.count) 条 · ⭐ 收藏 \(state.favoriteIps.count) 个")
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
            }
            Spacer(minLength: 0)
            let currentEmpty = (selectedTab == 0) ? state.switchHistory.isEmpty : state.favoriteIps.isEmpty
            if !currentEmpty {
                Button {
                    showClearConfirm = true
                } label: {
                    Text("清空")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(CFNewTheme.errorColor(dark))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .cfnewGlassPill()
            }
        }
    }

    // MARK: - 分段标签

    private func tabPicker(_ state: AppState) -> some View {
        HStack(spacing: 8) {
            tabButton(title: "切换历史", count: state.switchHistory.count, index: 0)
            tabButton(title: "收藏", count: state.favoriteIps.count, index: 1)
        }
    }

    private func tabButton(title: String, count: Int, index: Int) -> some View {
        let selected = selectedTab == index
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) { selectedTab = index }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 14, weight: selected ? .bold : .semibold))
                Text("(\(count))")
                    .font(.system(size: 12, weight: .medium))
                    .opacity(0.8)
            }
            .foregroundColor(CFNewTheme.textPrimary(dark))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .cfnewGlassPill(tint: selected ? (index == 0 ? Color.cyan.opacity(dark ? 0.32 : 0.22) : Color(hex: 0xFFC107, alpha: dark ? 0.30 : 0.22)) : CFNewTheme.tabUnselected(dark))
    }

    // MARK: - 切换历史

    @ViewBuilder
    private func historyList(_ state: AppState) -> some View {
        if state.switchHistory.isEmpty {
            emptyCard(title: "暂无切换记录", subtitle: "连接后每次自动/手动换 IP 都会记录在这里")
        } else {
            ForEach(state.switchHistory) { record in
                HistoryRecordCard(record: record)
            }
        }
    }

    // MARK: - 收藏

    @ViewBuilder
    private func favoritesList(_ state: AppState) -> some View {
        if state.favoriteIps.isEmpty {
            emptyCard(title: "还没有收藏的 IP", subtitle: "遇到好 IP 时点 ⭐ 收藏，会同时记下运营商和网络环境（WiFi / 移动数据）")
        } else {
            ForEach(state.favoriteIps) { fav in
                FavoriteCard(fav: fav)
            }
        }
    }

    private func emptyCard(title: String, subtitle: String) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(CFNewTheme.textPrimary(dark))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundColor(CFNewTheme.textSecondary(dark))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .cfnewGlassCard(cornerRadius: 24)
    }
}

// MARK: - 历史记录卡片

private struct HistoryRecordCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    let record: SwitchRecord

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        let favorited = store.state.favoriteIps.contains(where: { $0.ip == record.toIp && $0.port == store.state.port })
        let score = IpRanker.scoreOf(downloadSpeedMBps: record.displaySpeedMBps, avgLatencyMs: record.displayLatencyMs, packetLossPercent: record.packetLoss)
        let dead = record.displaySpeedMBps <= 0

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                TonalPill(text: record.reason.label, containerColor: CFNewTheme.secondaryContainer(dark), contentColor: CFNewTheme.onSecondaryContainer(dark))
                if let label = ProbeModes.isMeasuredMode(record.probeMode) ? (ProbeModes.targetOf(record.probeMode)?.measuredLabel ?? "实测") : nil {
                    TonalPill(text: label, containerColor: CFNewTheme.primaryContainer(dark), contentColor: CFNewTheme.onPrimaryContainer(dark))
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(record.formattedTime)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
                    Text(dead ? "0速" : "\(score)分")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(dead ? CFNewTheme.textTertiary(dark) : CFNewTheme.scoreTierColor(score: score, dead: dead, dark: dark))
                }
            }

            if !record.toIp.isEmpty {
                HStack(spacing: 6) {
                    Text("\(record.countryFlag) \(record.countryName) · \(record.regionCode.isEmpty ? "N/A" : record.regionCode.uppercased())")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    Button {
                        store.toggleFavoriteRecord(record)
                    } label: {
                        Image(systemName: favorited ? "star.fill" : "star")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .foregroundColor(favorited ? CFNewTheme.favorite(dark) : CFNewTheme.textSecondary(dark))
                    }
                    .cfnewGlassCircle(tint: CFNewTheme.chipBackground(dark))
                    .accessibilityLabel(favorited ? "已收藏，点按取消" : "收藏这个 IP")
                }
                Text("新 IP：\(record.toIp)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                    .fixedSize(horizontal: false, vertical: true)
                Text(record.fromIp.isEmpty ? "旧 IP：—（首次连接）" : "旧 IP：\(record.fromIp)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
                    .lineLimit(1)
            }

            HStack(spacing: 10) {
                Text(String(format: "%.1f ms", record.displayLatencyMs))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(CFNewTheme.latencyAccent(record.displayLatencyMs, dark: dark))
                Text(String(format: "%.2f MB/s", record.displaySpeedMBps))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(CFNewTheme.speedAccent(record.displaySpeedMBps, dark: dark))
                if record.packetLoss > 0 {
                    Text(String(format: "丢包 %.0f%%", record.packetLoss))
                        .font(.system(size: 11))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
                }
            }

            HStack(spacing: 6) {
                if !record.nodeRemark.isEmpty {
                    Text("节点 \(record.nodeRemark)")
                        .font(.system(size: 10))
                        .foregroundColor(CFNewTheme.textTertiary(dark))
                        .lineLimit(1)
                }
                if !record.networkLabel.isEmpty {
                    Text("· \(record.networkLabel)")
                        .font(.system(size: 10))
                        .foregroundColor(CFNewTheme.textTertiary(dark))
                }
                if !record.targetCountryLabel.isEmpty {
                    Text("· 目标 \(record.targetCountryLabel)")
                        .font(.system(size: 10))
                        .foregroundColor(CFNewTheme.textTertiary(dark))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    store.deleteHistoryRecord(record.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(CFNewTheme.textTertiary(dark))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel("删除记录")
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cfnewGlassCard(cornerRadius: 22)
    }
}

// MARK: - 收藏卡片（一键使用）

private struct FavoriteCard: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    let fav: FavoriteIpRecord

    private var dark: Bool { colorScheme == .dark }

    var body: some View {
        let dead = fav.downloadSpeedMBps <= 0
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(fav.countryFlag) \(fav.countryName)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                        .lineLimit(1)
                    Text("端口 :\(fav.port) · \(fav.regionDisplayLabel)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(CFNewTheme.textSecondary(dark))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(dead ? "0速" : "\(fav.score)分")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(dead ? CFNewTheme.textTertiary(dark) : CFNewTheme.scoreTierColor(score: fav.score, dead: dead, dark: dark))
                    Text(fav.formattedTime)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(CFNewTheme.textTertiary(dark))
                }
            }

            Text(fav.ip)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundColor(CFNewTheme.textPrimary(dark))
                .lineLimit(2)
                .minimumScaleFactor(0.7)

            HStack(spacing: 8) {
                Text(fav.probeLabel)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(CFNewTheme.textPrimary(dark))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(CFNewTheme.chipBackground(dark))
                    .clipShape(Capsule())
                Text(String(format: "%.1f ms", fav.avgLatencyMs))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(CFNewTheme.latencyAccent(fav.avgLatencyMs, dark: dark))
                Text(String(format: "%.2f MB/s", fav.downloadSpeedMBps))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(CFNewTheme.speedAccent(fav.downloadSpeedMBps, dark: dark))
            }

            Text("📶 \(fav.envLabel)")
                .font(.system(size: 11))
                .foregroundColor(CFNewTheme.textSecondary(dark))

            if !fav.note.isEmpty {
                Text("备注：\(fav.note)")
                    .font(.system(size: 11))
                    .foregroundColor(CFNewTheme.textSecondary(dark))
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    store.connectOrSwitchToFavorite(fav)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 12, weight: .bold))
                        Text("一键使用")
                            .font(.system(size: 14, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .cfnewProminentButton(tint: CFNewTheme.accentBlue(dark))

                Button {
                    store.removeFavorite(fav.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 40, height: 38)
                        .foregroundColor(CFNewTheme.textPrimary(dark))
                }
                .cfnewGlassCircle()
                .accessibilityLabel("删除收藏 \(fav.ip)")
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cfnewGlassCard(cornerRadius: 22)
    }
}
