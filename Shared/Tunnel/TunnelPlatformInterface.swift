import Foundation
import Network
import NetworkExtension
import Libbox

/// 网络接口迭代器（getInterfaces 返回值）
final class TunnelNetworkInterfaceIterator: NSObject, LibboxNetworkInterfaceIteratorProtocol {
    private let items: [LibboxNetworkInterface]
    private var index = 0

    init(_ items: [LibboxNetworkInterface]) {
        self.items = items
        super.init()
    }

    func hasNext() -> Bool {
        index < items.count
    }

    func next() -> LibboxNetworkInterface? {
        guard index < items.count else { return nil }
        let item = items[index]
        index += 1
        return item
    }
}

/// PacketTunnel 扩展的 Libbox 平台接口（对应 Libbox 1.14.11 gomobile 头文件 `LibboxPlatformInterface` 协议）：
/// - `openTun`：把 Libbox 的 TunOptions 翻译成 `NEPacketTunnelNetworkSettings` 并 `setTunnelNetworkSettings`，
///   再把 TUN 文件描述符交回 Libbox；
/// - `startDefaultInterfaceMonitor` / `getInterfaces`：基于 `NWPathMonitor` 向 Libbox 汇报默认接口；
/// - 其余（shell / bridge / tailscale / ssh / 通知）在 CFNew 场景下不可用，提供安全空实现。
final class TunnelPlatformInterface: NSObject, LibboxPlatformInterfaceProtocol, LibboxCommandServerHandlerProtocol {

    private weak var provider: NEPacketTunnelProvider?
    private var nwMonitor: NWPathMonitor?
    private var lastNetworkPath: String?
    private let monitorLock = NSLock()

    init(provider: NEPacketTunnelProvider) {
        self.provider = provider
        super.init()
    }

    private func error(_ message: String) -> NSError {
        NSError(domain: "CFNewTunnel", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // MARK: - openTun

    func openTun(_ options: LibboxTunOptionsProtocol?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        guard let options = options, let ret0_ = ret0_ else {
            throw error("Nil tun options")
        }
        guard let provider = provider else {
            throw error("Missing provider")
        }

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
        settings.mtu = NSNumber(value: options.getMTU())

        // IPv4 / IPv6 接口地址
        var ipv4Address: [String] = []
        var ipv4Mask: [String] = []
        if let iterator = options.getInet4Address() {
            while iterator.hasNext() {
                guard let prefix = iterator.next() else { break }
                ipv4Address.append(prefix.address())
                ipv4Mask.append(prefix.mask())
            }
        }
        var ipv6Address: [String] = []
        var ipv6PrefixLengths: [NSNumber] = []
        if let iterator = options.getInet6Address() {
            while iterator.hasNext() {
                guard let prefix = iterator.next() else { break }
                ipv6Address.append(prefix.address())
                ipv6PrefixLengths.append(NSNumber(value: prefix.prefix()))
            }
        }

        if options.getAutoRoute() {
            // ---- IPv4 路由 ----
            var ipv4Routes: [NEIPv4Route] = []
            var ipv4ExcludeRoutes: [NEIPv4Route] = []
            if let iterator = options.getInet4RouteAddress(), iterator.hasNext() {
                while iterator.hasNext() {
                    guard let prefix = iterator.next() else { break }
                    ipv4Routes.append(NEIPv4Route(destinationAddress: prefix.address(), subnetMask: prefix.mask()))
                }
            } else {
                ipv4Routes.append(NEIPv4Route.default())
            }
            if let iterator = options.getInet4RouteExcludeAddress() {
                while iterator.hasNext() {
                    guard let prefix = iterator.next() else { break }
                    ipv4ExcludeRoutes.append(NEIPv4Route(destinationAddress: prefix.address(), subnetMask: prefix.mask()))
                }
            }
            if !ipv4Address.isEmpty {
                let ipv4Settings = NEIPv4Settings(addresses: ipv4Address, subnetMasks: ipv4Mask)
                ipv4Settings.includedRoutes = ipv4Routes
                ipv4Settings.excludedRoutes = ipv4ExcludeRoutes
                settings.ipv4Settings = ipv4Settings
            }

            // ---- IPv6 路由 ----
            var ipv6Routes: [NEIPv6Route] = []
            var ipv6ExcludeRoutes: [NEIPv6Route] = []
            if let iterator = options.getInet6RouteAddress(), iterator.hasNext() {
                while iterator.hasNext() {
                    guard let prefix = iterator.next() else { break }
                    ipv6Routes.append(NEIPv6Route(destinationAddress: prefix.address(), networkPrefixLength: NSNumber(value: prefix.prefix())))
                }
            } else {
                ipv6Routes.append(NEIPv6Route.default())
            }
            if let iterator = options.getInet6RouteExcludeAddress() {
                while iterator.hasNext() {
                    guard let prefix = iterator.next() else { break }
                    ipv6ExcludeRoutes.append(NEIPv6Route(destinationAddress: prefix.address(), networkPrefixLength: NSNumber(value: prefix.prefix())))
                }
            }
            if !ipv6Address.isEmpty {
                let ipv6Settings = NEIPv6Settings(addresses: ipv6Address, networkPrefixLengths: ipv6PrefixLengths)
                ipv6Settings.includedRoutes = ipv6Routes
                ipv6Settings.excludedRoutes = ipv6ExcludeRoutes
                settings.ipv6Settings = ipv6Settings
            }

            // ---- DNS ----
            var dnsServers: [String] = []
            if let dnsMode = options.getDNSMode(), dnsMode.value != LibboxDNSModeDisabled {
                if let iterator = try? options.getDNSServerAddress() {
                    while iterator.hasNext() {
                        dnsServers.append(iterator.next())
                    }
                }
            }
            if !dnsServers.isEmpty {
                settings.dnsSettings = NEDNSSettings(servers: dnsServers)
            }
        } else {
            if !ipv4Address.isEmpty {
                settings.ipv4Settings = NEIPv4Settings(addresses: ipv4Address, subnetMasks: ipv4Mask)
            }
            if !ipv6Address.isEmpty {
                settings.ipv6Settings = NEIPv6Settings(addresses: ipv6Address, networkPrefixLengths: ipv6PrefixLengths)
            }
        }

        // 等待 setTunnelNetworkSettings 完成（openTun 由 Go 侧在后台线程同步调用）
        let semaphore = DispatchSemaphore(value: 0)
        let result = TunOpenResult()
        provider.setTunnelNetworkSettings(settings) { err in
            if let err = err {
                result.error = err
                semaphore.signal()
                return
            }
            result.error = nil
            semaphore.signal()
        }
        semaphore.wait()

        if let err = result.error {
            throw err
        }

        // 取 TUN 文件描述符：优先 packetFlow.socket.fileDescriptor（KVC），回退 LibboxGetTunnelFileDescriptor()
        var tunFD: Int32 = -1
        if let kvcValue = provider.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? NSNumber, kvcValue.int32Value >= 0 {
            tunFD = kvcValue.int32Value
        } else if let rawValue = provider.packetFlow.value(forKeyPath: "socket.fileDescriptor") as? Int32, rawValue >= 0 {
            tunFD = rawValue
        } else {
            let loopFD = LibboxGetTunnelFileDescriptor()
            if loopFD != -1 { tunFD = loopFD }
        }
        if tunFD < 0 {
            throw error("Missing tunnel file descriptor")
        }
        ret0_.pointee = tunFD
    }

    private final class TunOpenResult {
        var error: Error?
    }

    // MARK: - 默认接口监控（NWPathMonitor）

    func usePlatformAutoDetectInterfaceControl() -> Bool { false }

    func autoDetectInterfaceControl(_ fd: Int32) throws {}

    func startDefaultInterfaceMonitor(_ listener: LibboxInterfaceUpdateListenerProtocol?) throws {
        guard let listener = listener else { return }
        monitorLock.lock()
        nwMonitor?.cancel()
        let monitor = NWPathMonitor()
        nwMonitor = monitor
        lastNetworkPath = nil
        monitorLock.unlock()

        let semaphore = DispatchSemaphore(value: 0)
        let signaled = SignaledFlag()
        monitor.pathUpdateHandler = { [weak self] path in
            self?.onUpdateDefaultInterface(listener, path)
            if signaled.trySignal() {
                semaphore.signal()
            }
            monitor.pathUpdateHandler = { [weak self] path in
                self?.onUpdateDefaultInterface(listener, path)
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.cfst.cfnew.interface.monitor"))
        semaphore.wait()
    }

    private final class SignaledFlag {
        private let lock = NSLock()
        private var value = false
        func trySignal() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if value { return false }
            value = true
            return true
        }
    }

    private func onUpdateDefaultInterface(_ listener: LibboxInterfaceUpdateListenerProtocol, _ path: NWPath) {
        let networkPath = describeNetworkPath(path)
        listener.updateNetworkPath(networkPath)
        monitorLock.lock()
        let unchanged = (networkPath == lastNetworkPath)
        if !unchanged { lastNetworkPath = networkPath }
        monitorLock.unlock()
        if unchanged { return }

        guard path.status != .unsatisfied, let defaultInterface = path.availableInterfaces.first else {
            listener.updateDefaultInterface("", interfaceIndex: -1, isExpensive: false, isConstrained: false)
            return
        }
        listener.updateDefaultInterface(
            defaultInterface.name,
            interfaceIndex: Int32(defaultInterface.index),
            isExpensive: path.isExpensive,
            isConstrained: path.isConstrained
        )
    }

    private func describeNetworkPath(_ path: NWPath) -> String {
        var components: [String] = []
        switch path.status {
        case .satisfied: components.append("satisfied")
        case .unsatisfied: components.append("unsatisfied")
        case .requiresConnection: components.append("requiresConnection")
        @unknown default: components.append("unknown")
        }
        if !path.availableInterfaces.isEmpty {
            components.append("interfaces=" + path.availableInterfaces.map { "\($0.name)#\($0.index)/\($0.type)" }.joined(separator: ","))
        }
        if !path.gateways.isEmpty {
            components.append("gateways=" + path.gateways.map { "\($0)" }.sorted().joined(separator: ","))
        }
        if path.supportsIPv4 { components.append("ipv4") }
        if path.supportsIPv6 { components.append("ipv6") }
        if path.supportsDNS { components.append("dns") }
        if path.isExpensive { components.append("expensive") }
        if path.isConstrained { components.append("constrained") }
        return components.joined(separator: " ")
    }

    func closeDefaultInterfaceMonitor(_ listener: LibboxInterfaceUpdateListenerProtocol?) throws {
        monitorLock.lock()
        nwMonitor?.cancel()
        nwMonitor = nil
        lastNetworkPath = nil
        monitorLock.unlock()
    }

    func getInterfaces() throws -> LibboxNetworkInterfaceIteratorProtocol {
        monitorLock.lock()
        let monitor = nwMonitor
        monitorLock.unlock()
        guard let monitor = monitor else {
            return TunnelNetworkInterfaceIterator([])
        }
        let path = monitor.currentPath
        if path.status == .unsatisfied {
            return TunnelNetworkInterfaceIterator([])
        }
        var interfaces: [LibboxNetworkInterface] = []
        for item in path.availableInterfaces {
            let interface = LibboxNetworkInterface()
            interface.name = item.name
            interface.index = Int32(item.index)
            switch item.type {
            case .wifi: interface.type = LibboxInterfaceTypeWIFI
            case .cellular: interface.type = LibboxInterfaceTypeCellular
            case .wiredEthernet: interface.type = LibboxInterfaceTypeEthernet
            default: interface.type = LibboxInterfaceTypeOther
            }
            interface.metered = path.isExpensive
            interfaces.append(interface)
        }
        return TunnelNetworkInterfaceIterator(interfaces)
    }

    // MARK: - 其余平台能力（CFNew 不使用）

    func findConnectionOwner(
        _ ipProtocol: Int32,
        sourceAddress: String?,
        sourcePort: Int32,
        destinationAddress: String?,
        destinationPort: Int32
    ) throws -> LibboxConnectionOwner {
        throw error("findConnectionOwner not implemented")
    }

    func includeAllNetworks() -> Bool { false }

    func underNetworkExtension() -> Bool { true }

    func underAppStore() -> Bool { false }

    func clearDNSCache() {}

    func readWIFIState() -> LibboxWIFIState? { nil }

    func readSystemSSHHostKey(_ error: NSErrorPointer) -> String { "" }

    func lookupSFTPServer(_ error: NSErrorPointer) -> String { "" }

    func tailscaleHostname() -> String { "" }

    func lookupUser(_ username: String?) throws -> LibboxPlatformUser {
        throw error("lookupUser not implemented")
    }

    func openShellSession(
        _ user: LibboxPlatformUser?,
        command: String?,
        environ: LibboxStringIteratorProtocol?,
        term: String?,
        rows: Int32,
        cols: Int32
    ) throws -> LibboxShellSessionProtocol {
        throw error("openShellSession not implemented")
    }

    func usePlatformShell() -> Bool { false }

    func checkPlatformShell() throws {}

    func usePlatformBridge() -> Bool { false }

    func createBridge(_ options: LibboxBridgeOptions?) throws -> LibboxBridgeSessionProtocol {
        throw error("createBridge not implemented")
    }

    func localDNSTransport() -> LibboxLocalDNSTransportProtocol? { nil }

    func sendNotification(_ notification: LibboxNotification?) throws {}

    func cancelNotification(_ identifier: String?, typeID: Int32) throws {}

    func registerMyInterface(_ name: String?) {}

    func startNeighborMonitor(_ listener: LibboxNeighborUpdateListenerProtocol?) throws {}

    func closeNeighborMonitor(_ listener: LibboxNeighborUpdateListenerProtocol?) throws {}

    // MARK: - LibboxCommandServerHandlerProtocol

    func connectSSHAgent(_ ret0_: UnsafeMutablePointer<Int32>?) throws {
        throw error("connectSSHAgent not implemented")
    }

    func getSystemProxyStatus() throws -> LibboxSystemProxyStatus {
        throw error("getSystemProxyStatus not implemented")
    }

    func serviceReload() throws {}

    func serviceStop() throws {}

    func setSystemProxyEnabled(_ enabled: Bool) throws {
        throw error("setSystemProxyEnabled not implemented")
    }

    func triggerNativeCrash() throws {}

    func writeDebugMessage(_ message: String?) {}
}
