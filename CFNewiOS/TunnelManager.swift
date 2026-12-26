import Foundation
import NetworkExtension

/// PacketTunnel 扩展管理：安装 VPN 配置、启动 / 停止隧道、收发扩展消息、转发连接状态变化。
final class TunnelManager {

    static let shared = TunnelManager()
    static let tunnelBundleID = "com.cfst.cfnew.ios.tunnel"
    static let vpnDescription = "CFNew 优选"

    private(set) var manager: NETunnelProviderManager?
    /// 连接状态变化（主线程回调）
    var onStatusChange: ((NEVPNStatus) -> Void)?

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(vpnStatusDidChange(_:)),
            name: .NEVPNStatusDidChange,
            object: nil
        )
    }

    @objc private func vpnStatusDidChange(_ notification: Notification) {
        let status = (notification.object as? NEVPNConnection)?.status ?? .invalid
        DispatchQueue.main.async { [weak self] in
            self?.onStatusChange?(status)
        }
    }

    var status: NEVPNStatus {
        manager?.connection.status ?? .invalid
    }

    var isConnected: Bool {
        status == .connected
    }

    /// 读取（或创建）VPN 配置管理器
    func loadManager(completion: @escaping (NETunnelProviderManager?, Error?) -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            if let error = error {
                DispatchQueue.main.async { completion(nil, error) }
                return
            }
            let existing = managers?.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == TunnelManager.tunnelBundleID
            })
            let mgr = existing ?? NETunnelProviderManager()
            if existing == nil {
                let proto = NETunnelProviderProtocol()
                proto.providerBundleIdentifier = TunnelManager.tunnelBundleID
                proto.serverAddress = "127.0.0.1"
                proto.providerConfiguration = ["mode": "cfnew"]
                proto.includeAllNetworks = false
                if #available(iOS 16.4, *) {
                    proto.excludeAPNs = false
                }
                mgr.protocolConfiguration = proto
                mgr.localizedDescription = TunnelManager.vpnDescription
                mgr.isEnabled = true
                mgr.isOnDemandEnabled = false
            }
            self?.manager = mgr
            DispatchQueue.main.async { completion(mgr, nil) }
        }
    }

    /// 启动隧道（配置内容已由 AppStore 写入 App Group 的 pending-config.json）
    func startTunnel(completion: @escaping (Error?) -> Void) {
        NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, error in
            if let error = error {
                DispatchQueue.main.async { completion(error) }
                return
            }
            let existing = managers?.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == TunnelManager.tunnelBundleID
            })
            let mgr = existing ?? NETunnelProviderManager()
            if existing == nil {
                let proto = NETunnelProviderProtocol()
                proto.providerBundleIdentifier = TunnelManager.tunnelBundleID
                proto.serverAddress = "127.0.0.1"
                proto.providerConfiguration = ["mode": "cfnew"]
                proto.includeAllNetworks = false
                if #available(iOS 16.4, *) {
                    proto.excludeAPNs = false
                }
                mgr.protocolConfiguration = proto
                mgr.localizedDescription = TunnelManager.vpnDescription
                mgr.isEnabled = true
                mgr.isOnDemandEnabled = false
            }
            self?.manager = mgr
            let saveAndStart: () -> Void = {
                mgr.saveToPreferences { saveError in
                    if let saveError = saveError {
                        DispatchQueue.main.async { completion(saveError) }
                        return
                    }
                    mgr.loadFromPreferences { loadError in
                        if let loadError = loadError {
                            DispatchQueue.main.async { completion(loadError) }
                            return
                        }
                        DispatchQueue.main.async {
                            do {
                                try mgr.connection.startVPNTunnel()
                                completion(nil)
                            } catch {
                                completion(error)
                            }
                        }
                    }
                }
            }
            if existing != nil && mgr.isEnabled {
                saveAndStart()
            } else {
                saveAndStart()
            }
        }
    }

    func stopTunnel() {
        manager?.connection.stopVPNTunnel()
    }

    /// 发送消息给扩展（单次回复）
    func sendMessage(_ message: TunnelMessage, completion: @escaping (TunnelReply?) -> Void) {
        guard let session = manager?.connection as? NETunnelProviderSession else {
            DispatchQueue.main.async { completion(TunnelReply(ok: false, error: "隧道会话不可用")) }
            return
        }
        guard let data = message.encode() else {
            DispatchQueue.main.async { completion(TunnelReply(ok: false, error: "消息编码失败")) }
            return
        }
        do {
            try session.sendProviderMessage(data) { replyData in
                let reply = TunnelReply.decode(replyData)
                DispatchQueue.main.async { completion(reply) }
            }
        } catch {
            DispatchQueue.main.async { completion(TunnelReply(ok: false, error: error.localizedDescription)) }
        }
    }
}
