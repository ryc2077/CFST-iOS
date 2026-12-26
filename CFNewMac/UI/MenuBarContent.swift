import SwiftUI
import AppKit

/// 菜单栏图标 + 实时短徽标（已连接时显示 `HK 51ms` 形式；优选 / 连接中只显示图标）。
struct MenuBarStatusLabel: View {
    @ObservedObject var store: AppStore

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName)
            if let badge = badgeText {
                Text(badge)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
            }
        }
    }

    private var iconName: String {
        switch store.state.vpnStatus {
        case .connected: return "shield.fill"
        case .connecting, .optimizing: return "shield.lefthalf.filled"
        case .disconnected: return "shield"
        }
    }

    private var badgeText: String? {
        let state = store.state
        guard state.vpnStatus == .connected, !state.activeIp.isEmpty, let r = state.activeResult else { return nil }
        let code: String = {
            if !r.countryCode.isEmpty { return r.countryCode.uppercased() }
            let region = r.regionCode.trimmingCharacters(in: .whitespaces).uppercased()
            return region.isEmpty ? "??" : String(region.prefix(2))
        }()
        let ms = Int(r.effectiveLatencyMs.rounded())
        return "\(code) \(ms)ms"
    }
}

/// 菜单栏快捷菜单（MenuBarExtra .menu 样式）。
struct MenuBarContent: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let state = store.state
        let connected = state.vpnStatus == .connected
        let busy = state.isBusy

        // ---- 状态信息 ----
        Text(statusTitle(state))
        if let r = state.activeResult, !state.activeIp.isEmpty {
            Text("\(r.countryFlag) \(r.countryName) · \(r.regionCode.isEmpty ? "N/A" : r.regionCode.uppercased()) · \(String(format: "%.0f ms", r.effectiveLatencyMs))")
            Text("\(r.ipAddress) · 下载 \(String(format: "%.1f MB/s", r.effectiveSpeedMBps))")
            Text("\(state.runMode.shortLabel) · \(state.networkLabel)")
        } else if busy {
            Text("\(state.optimizeStage.isEmpty ? "优选" : state.optimizeStage)：\(state.progress.status)")
        } else {
            Text("\(state.runMode.shortLabel) · \(state.networkLabel)")
        }

        Divider()

        // ---- 快捷操作 ----
        Button(state.isActiveOrBusy ? "断开连接" : "一键连接") {
            if state.isActiveOrBusy {
                store.disconnect()
            } else {
                store.connect()
            }
        }
        .disabled(state.vpnStatus == .disconnected && state.nodes.isEmpty)

        Button("太慢了 · 重测") {
            store.onSlowButtonPressed()
        }
        .disabled(!connected || state.isOptimizing)

        Toggle("连接保持", isOn: Binding(
            get: { store.state.keepConnection },
            set: { store.setKeepConnection($0) }
        ))
        .disabled(!connected)

        Menu("测速服务：\(state.probeTarget.emoji) \(state.probeTarget.displayName)") {
            ForEach(ProbeTarget.allCases) { target in
                Button {
                    store.setProbeTarget(target)
                } label: {
                    if target == state.probeTarget {
                        Label("\(target.emoji) \(target.displayName)", systemImage: "checkmark")
                    } else {
                        Text("\(target.emoji) \(target.displayName)")
                    }
                }
            }
        }
        .disabled(state.isOptimizing)

        Divider()

        Button("打开主窗口") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }

        Button("退出 CFNew 优选") {
            NSApp.terminate(nil)
        }
    }

    private func statusTitle(_ state: AppState) -> String {
        switch state.vpnStatus {
        case .connected: return state.isOptimizing ? "已连接 · 优选新 IP 中…" : "已连接"
        case .connecting: return "正在连接…"
        case .optimizing: return "正在优选 IP…"
        case .disconnected: return "未连接"
        }
    }
}
