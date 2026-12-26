import Foundation

/// cfnew 订阅里的代理协议（WS 传输）。
enum ProxyProtocol: String, Codable {
    case vless = "VLESS"
    case trojan = "Trojan"

    var label: String { rawValue }
}

/// 一个 cfnew 节点。
///
/// 从订阅里解析出来时保留 uuid/password、TLS SNI、WS Host/Path、ALPN、指纹等全部字段；
/// 应用优选 IP 时 **只替换 `server`（以及可选的 `port`）**，其余字段原样保留。
struct CfNewNode: Codable, Equatable, Identifiable {
    var remark: String
    var proxyProtocol: ProxyProtocol
    var server: String
    var port: Int = 443
    var uuid: String = ""
    var password: String = ""
    var sni: String = ""
    var wsHost: String = ""
    var wsPath: String = "/"
    var alpn: [String] = []
    var fingerprint: String = ""
    var flow: String = ""
    var allowInsecure: Bool = false
    var security: String = "tls"   // "tls" / "none"
    var sourceUri: String = ""

    var id: String { stableKey }

    enum CodingKeys: String, CodingKey {
        case remark, proxyProtocol, server, port, uuid, password, sni, wsHost, wsPath
        case alpn, fingerprint, flow, allowInsecure, security, sourceUri
    }

    init(remark: String, proxyProtocol: ProxyProtocol, server: String, port: Int = 443) {
        self.remark = remark
        self.proxyProtocol = proxyProtocol
        self.server = server
        self.port = port
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        remark = try c.decodeIfPresent(String.self, forKey: .remark) ?? ""
        proxyProtocol = try c.decodeIfPresent(ProxyProtocol.self, forKey: .proxyProtocol) ?? .vless
        server = try c.decodeIfPresent(String.self, forKey: .server) ?? ""
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 443
        uuid = try c.decodeIfPresent(String.self, forKey: .uuid) ?? ""
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        sni = try c.decodeIfPresent(String.self, forKey: .sni) ?? ""
        wsHost = try c.decodeIfPresent(String.self, forKey: .wsHost) ?? ""
        wsPath = try c.decodeIfPresent(String.self, forKey: .wsPath) ?? "/"
        alpn = try c.decodeIfPresent([String].self, forKey: .alpn) ?? []
        fingerprint = try c.decodeIfPresent(String.self, forKey: .fingerprint) ?? ""
        flow = try c.decodeIfPresent(String.self, forKey: .flow) ?? ""
        allowInsecure = try c.decodeIfPresent(Bool.self, forKey: .allowInsecure) ?? false
        security = try c.decodeIfPresent(String.self, forKey: .security) ?? "tls"
        sourceUri = try c.decodeIfPresent(String.self, forKey: .sourceUri) ?? ""
    }

    var tlsEnabled: Bool {
        security.lowercased() == "tls" || security.lowercased() == "reality"
    }

    /// 显示给用户看的 Host/SNI（优先 SNI，其次 WS Host）
    var displayHost: String {
        if !sni.isEmpty { return sni }
        if !wsHost.isEmpty { return wsHost }
        return server
    }

    /// WebSocket 握手用的 Host 头
    var wsHostHeader: String {
        if !wsHost.isEmpty { return wsHost }
        if !sni.isEmpty { return sni }
        return server
    }

    /// sing-box TLS server_name（SNI）
    var tlsServerName: String {
        let header = wsHostHeader
        return sni.isEmpty ? header : sni
    }

    var path: String { wsPath.isEmpty ? "/" : wsPath }

    var displayName: String {
        remark.isEmpty ? "\(proxyProtocol.label) · \(displayHost)" : remark
    }

    /// 只替换 server（和可选 port）—— UUID、SNI、Host、path、ALPN、fp 全部保留
    func withServer(_ newServer: String, newPort: Int? = nil) -> CfNewNode {
        var copy = self
        copy.server = newServer
        if let newPort = newPort { copy.port = newPort }
        return copy
    }

    func withPort(_ newPort: Int) -> CfNewNode {
        var copy = self
        copy.port = newPort
        return copy
    }

    /// 去掉空白差异后的节点身份 key（订阅刷新后保持选中）
    var stableKey: String {
        "\(proxyProtocol.rawValue)|\(uuid)|\(password)|\(sni)|\(wsHost)|\(path)|\(wsHostHeader)|\(port)"
    }
}

/// 解析结果：成功节点 + 被跳过数量（XHTTP 仅 / 无效） + 识别出的格式
struct ParsedSubscription {
    var nodes: [CfNewNode] = []
    var xhttpSkipped: Int = 0
    var invalidSkipped: Int = 0
    var format: String = ""
    var warning: String? = nil

    var xhttpHint: String? {
        guard xhttpSkipped > 0 else { return nil }
        return "检测到 \(xhttpSkipped) 个 XHTTP 节点（当前内核仅支持 WS 传输）：请在 cfnew 面板开启 `ev=yes` (VLESS WS) 或 `et=yes` (Trojan WS)，并关闭 `ex=yes` (XHTTP)"
    }

    var countText: String {
        var text = "\(nodes.count) 个可用节点"
        if xhttpSkipped > 0 { text += " · 已跳过 \(xhttpSkipped) 个 XHTTP" }
        if invalidSkipped > 0 { text += " · 忽略了 \(invalidSkipped) 个无效项" }
        return text
    }
}
