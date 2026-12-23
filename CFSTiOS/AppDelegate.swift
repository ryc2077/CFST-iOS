import UIKit
import SwiftUI

/// iOS 12.0+ 应用入口。
/// - iOS 16.0+：使用 SwiftUI（iOS 26+ 全量 Liquid Glass，iOS 16–25 毛玻璃材质）
/// - iOS 12.0–15.x：使用 UIKit 传统界面（同一套核心测速引擎与设置存储）
@UIApplicationMain
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)

        if #available(iOS 16.0, *) {
            let viewModel = SpeedTestViewModel()
            let host = UIHostingController(rootView: ContentView().environmentObject(viewModel))
            window.rootViewController = host
        } else {
            let store = SpeedTestStore()
            let root = LegacyMainViewController(store: store)
            let nav = UINavigationController(rootViewController: root)
            window.rootViewController = nav
        }

        self.window = window
        window.makeKeyAndVisible()
        return true
    }
}
