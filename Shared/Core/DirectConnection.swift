import Foundation
import Network

/// 直连物理网络：在 TUN 模式下，测速 / Colo / 下载等「直连 Cloudflare 边缘」的连接必须绑定物理网卡，
/// 否则会被 sing-box TUN 接管（经当前代理绕一圈，测到的就不是直连延迟了）。
/// 系统代理模式下 requiredInterface 与默认路由一致，无副作用。
enum DirectConnection {

    static func parameters() -> NWParameters {
        let params = NWParameters.tcp
        if let iface = NetworkMonitor.shared.physicalInterface {
            params.requiredInterface = iface
        }
        return params
    }

    static func make(host: String, port: UInt16) -> NWConnection {
        let nwPort = NWEndpoint.Port(rawValue: port) ?? NWEndpoint.Port(rawValue: 443)!
        return NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters())
    }
}
