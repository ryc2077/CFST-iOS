import Foundation
import Network

/// 网络环境监听：WiFi / 移动数据 / 以太网 / 其他（与 Android NetworkMonitor.label 对齐）
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.cfst.cfnew.network.monitor")
    private var started = false

    private(set) var label: String = "检测中…"

    /// 网络环境标签变化回调（主线程）
    var onChange: ((String) -> Void)?

    func start() {
        if started { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let newLabel = NetworkMonitor.label(for: path)
            let changed = newLabel != self.label
            self.label = newLabel
            if changed {
                DispatchQueue.main.async {
                    self.onChange?(newLabel)
                }
            }
        }
        monitor.start(queue: queue)
    }

    static func label(for path: NWPath) -> String {
        if path.status != .satisfied { return "无网络" }
        guard let interface = path.availableInterfaces.first else { return "其他" }
        switch interface.type {
        case .wifi: return "WiFi"
        case .cellular: return "移动数据"
        case .wiredEthernet: return "以太网"
        default: return "其他"
        }
    }
}
