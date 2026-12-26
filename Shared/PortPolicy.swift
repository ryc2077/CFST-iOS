import Foundation

/// Cloudflare 边缘端口 → TLS 开关策略。
///
/// Cloudflare 的 HTTP（非 TLS）端口与 HTTPS（TLS）端口列表是固定的：
/// - 非 TLS：80, 8080, 8880, 2052, 2082, 2086, 2095
/// - TLS：443, 2053, 2083, 2087, 2096, 8443
/// 自定义端口不在以上列表时，沿用订阅节点自身的 security（tls / none）设置。
enum PortPolicy {
    static let cloudflareHttpPorts: Set<Int> = [80, 8080, 8880, 2052, 2082, 2086, 2095]
    static let cloudflareHttpsPorts: Set<Int> = [443, 2053, 2083, 2087, 2096, 8443]

    static func isCloudflareHttpPort(_ port: Int) -> Bool { cloudflareHttpPorts.contains(port) }
    static func isCloudflareHttpsPort(_ port: Int) -> Bool { cloudflareHttpsPorts.contains(port) }

    /// 最终是否对该端口启用 TLS
    static func tlsEnabled(for port: Int, nodeFallbackTls: Bool) -> Bool {
        if isCloudflareHttpPort(port) { return false }
        if isCloudflareHttpsPort(port) { return true }
        return nodeFallbackTls
    }

    /// Trojan 协议在非 TLS 端口（如 80）上的提醒文案；无提醒返回 nil
    static func nonTlsProtocolWarning(port: Int, proxyProtocol: ProxyProtocol, nodeFallbackTls: Bool) -> String? {
        if tlsEnabled(for: port, nodeFallbackTls: nodeFallbackTls) { return nil }
        if proxyProtocol != .trojan { return nil }
        return "当前节点为 Trojan 协议：Trojan 通常需要 TLS（443 等端口），在非 TLS 端口（如 80）上很可能无法连接。建议改用 443 · TLS，或换成 VLESS 节点。"
    }

    static func description(port: Int) -> String {
        if isCloudflareHttpPort(port) {
            return "端口 \(port) 属于 Cloudflare HTTP 端口：已关闭 TLS（明文 WebSocket），仅 VLESS 等支持无 TLS 的协议可用；速度通常比 443 快，但全程不加密。"
        }
        if isCloudflareHttpsPort(port) {
            return "端口 \(port) 属于 Cloudflare HTTPS 端口：已开启 TLS（保留 SNI / uTLS / ALPN）。"
        }
        return "自定义端口 \(port)：按订阅节点的 TLS 设置连接（已知 Cloudflare 端口会自动切换 TLS）。"
    }
}
