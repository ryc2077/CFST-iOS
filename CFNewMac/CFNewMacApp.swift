import SwiftUI
import AppKit

/// App 生命周期：退出前同步清理（停 sing-box 子进程 / 恢复系统代理 / 停 TUN）。
final class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 让 App 以普通前台应用启动（有 Dock 图标 + 菜单栏额外图标）
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppStore.shared.shutdown()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 双保险：applicationShouldTerminate 已处理；这里再调用一次（全部幂等）
        AppStore.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 关闭主窗口后留在菜单栏，不退出
        return false
    }
}

/// CFNew 优选 · macOS（Apple Silicon arm64）原生 SwiftUI 入口：
/// - 菜单栏 `MenuBarExtra`：实时状态徽标（如 `HK 51ms`）+ 快捷菜单（连接/断开、太慢了·重测、连接保持、测速服务、打开主窗口、退出）
/// - 主窗口：左侧玻璃侧边栏（仪表盘 | 历史与收藏 | 设置）
/// - macOS 26+：原生 Liquid Glass；macOS 13–25：毛玻璃 + 流动极光
/// - 内核：内置官方 sing-box 1.14.11 darwin-arm64 二进制（默认系统代理免密模式 / 可选 TUN 模式）
@main
struct CFNewMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore.shared

    var body: some Scene {
        WindowGroup("CFNew 优选", id: "main") {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .frame(minWidth: 940, minHeight: 640)
        }
        .defaultSize(width: 1100, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            MenuBarContent()
                .environmentObject(store)
        } label: {
            MenuBarStatusLabel(store: store)
        }
        .menuBarExtraStyle(.menu)
    }
}
