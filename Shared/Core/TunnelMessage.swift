import Foundation

/// App ⇄ PacketTunnel 扩展 的消息协议（经 NETunnelProviderSession.sendProviderMessage 传递 JSON）
enum TunnelMessageType: String {
    case ping = "ping"
    case applyConfig = "applyConfig"
    case optimize = "optimize"
    case cancelOptimize = "cancelOptimize"
}

struct TunnelMessage: Codable {
    var type: String
    var generation: Int? = nil
    var reason: SwitchReason? = nil
    var node: CfNewNode? = nil
    var config: OptimizeConfig? = nil
    var settings: CfNewSettings? = nil
    /// 当前生效的优选 IP（扩展需要用它作为「主出站」的 server 重新生成配置）
    var currentIp: String? = nil

    static func decode(_ data: Data?) -> TunnelMessage? {
        guard let data = data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(TunnelMessage.self, from: data)
    }

    func encode() -> Data? {
        try? JSONEncoder().encode(self)
    }
}

struct TunnelReply: Codable {
    var ok: Bool
    var error: String? = nil
    var version: String? = nil

    static func decode(_ data: Data?) -> TunnelReply? {
        guard let data = data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(TunnelReply.self, from: data)
    }

    func encode() -> Data? {
        try? JSONEncoder().encode(self)
    }
}
