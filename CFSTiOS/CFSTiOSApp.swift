import SwiftUI

@main
struct CFSTiOSApp: App {
    @StateObject private var viewModel = SpeedTestViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
        }
    }
}
