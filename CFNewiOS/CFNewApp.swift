import SwiftUI

/// CFNew 优选 · iOS / iPadOS 原生 SwiftUI 入口
/// - 最低 iOS 15.0，iPhone + iPad（UIDeviceFamily 1,2），全方向 + Split View / Stage Manager
/// - iOS 26+：原生 Liquid Glass；iOS 15–25（Dopamine / TrollStore）：毛玻璃 + 流动极光
/// - 真实 sing-box 内核（Libbox.xcframework 1.14.11 + NEPacketTunnelProvider）
@main
struct CFNewApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}
