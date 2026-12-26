import Foundation
import Network

/// 网络环境监听（macOS）：WiFi / 以太网 / 移动数据 / 其他 / 无网络；
/// 同时记录当前主路径的物理接口（en0 等），用于：
/// 1) `networksetup` 匹配当前活跃的网络服务（Wi-Fi / USB 10/100/1000 LAN …）；
/// 2) 测速 / Colo / 下载连接绑定物理网卡，绕开 sing-box TUN（TUN 模式）。
final class NetworkMonitor {
    static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.cfst.cfnew.macos.network.monitor")
    private var started = false
    private let lock = NSLock()

    private(set) var label: String = "检测中…"
    private var _interfaceName: String = ""
    private var _physicalInterface: NWInterface?

    /// 当前主路径上的物理接口名（en0 / en1 …；已过滤 utun / lo0 / awdl 等虚拟接口）
    var interfaceName: String {
        lock.lock()
        defer { lock.unlock() }
        return _interfaceName
    }

    /// 当前主路径上的物理接口（NWInterface，供 NWParameters.requiredInterface 绑定）
    var physicalInterface: NWInterface? {
        lock.lock()
        defer { lock.unlock() }
        return _physicalInterface
    }

    /// 网络环境标签变化回调（主线程）
    var onChange: ((String) -> Void)?
    /// 物理接口变化回调（主线程）——系统代理模式切网后需要把代理重新应用到新的网络服务
    var onInterfaceChange: ((String) -> Void)?

    func start() {
        if started { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let newLabel = NetworkMonitor.label(for: path)
            let iface = NetworkMonitor.preferredPhysicalInterface(in: path)
            let newIfaceName = iface?.name ?? ""

            self.lock.lock()
            let labelChanged = newLabel != self.label
            let ifaceChanged = newIfaceName != self._interfaceName
            self.label = newLabel
            self._interfaceName = newIfaceName
            self._physicalInterface = iface
            self.lock.unlock()

            if labelChanged || ifaceChanged {
                DispatchQueue.main.async {
                    if labelChanged { self.onChange?(newLabel) }
                    if ifaceChanged { self.onInterfaceChange?(newIfaceName) }
                }
            }
        }
        monitor.start(queue: queue)
    }

    static func label(for path: NWPath) -> String {
        if path.status != .satisfied { return "无网络" }
        if path.usesInterfaceType(.wifi) { return "WiFi" }
        if path.usesInterfaceType(.wiredEthernet) { return "以太网" }
        if path.usesInterfaceType(.cellular) { return "移动数据" }
        return "其他"
    }

    /// 是否物理接口（排除 utun / lo0 / awdl / llw / anpi / bridge 等虚拟接口）
    static func isPhysical(_ interface: NWInterface) -> Bool {
        switch interface.type {
        case .wifi, .wiredEthernet, .cellular:
            return true
        default:
            let name = interface.name
            let virtualPrefixes = ["utun", "lo", "awdl", "llw", "anpi", "bridge", "gif", "stf", "ap", "p2p", "XHC", "vmenet", "feth"]
            return !virtualPrefixes.contains(where: { name.hasPrefix($0) })
        }
    }

    /// 主路径上的首选物理接口：优先 wifi / wiredEthernet，其次其他物理接口
    static func preferredPhysicalInterface(in path: NWPath) -> NWInterface? {
        let available = path.availableInterfaces
        if let typed = available.first(where: { $0.type == .wifi || $0.type == .wiredEthernet }) {
            return typed
        }
        return available.first(where: { isPhysical($0) })
    }
}
