import Foundation

// MARK: - 网络协议模式（主界面左上角胶囊菜单一键切换，持久化）

enum IPMode: Int, CaseIterable, Codable {
    case ipv4 = 0
    case ipv6 = 1
    case dualStack = 2

    var order: Int { rawValue }

    var title: String {
        switch self {
        case .ipv4: return "IPv4"
        case .ipv6: return "IPv6"
        case .dualStack: return "双栈"
        }
    }

    var detail: String {
        switch self {
        case .ipv4: return "仅测试 IPv4 网段"
        case .ipv6: return "仅测试 IPv6 网段"
        case .dualStack: return "IPv4 与 IPv6 网段各采样一半节点"
        }
    }

    var includesIpv4: Bool { self == .ipv4 || self == .dualStack }
    var includesIpv6: Bool { self == .ipv6 || self == .dualStack }

    static func fromOrder(_ order: Int) -> IPMode {
        IPMode(rawValue: order) ?? .ipv4
    }
}

// MARK: - 连接端口模式（设置页一键选择）

/// - `TLS_443`  443 · TLS（Cloudflare 标准 HTTPS 端口，TLS 开启）
/// - `HTTP_80`  80 · 非 TLS（Cloudflare 标准 HTTP 端口，关闭 TLS；Trojan 节点不适用）
/// - `CUSTOM`   自定义端口（按端口判断 TLS）
enum PortMode: String, CaseIterable, Codable {
    case tls443 = "TLS_443"
    case http80 = "HTTP_80"
    case custom = "CUSTOM"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tls443: return "443 · TLS"
        case .http80: return "80 · 非 TLS"
        case .custom: return "自定义"
        }
    }

    var fixedPort: Int? {
        switch self {
        case .tls443: return 443
        case .http80: return 80
        case .custom: return nil
        }
    }

    static func fromId(_ id: String?) -> PortMode {
        guard let id = id else { return .tls443 }
        return PortMode(rawValue: id) ?? .tls443
    }

    static func fromPort(_ port: Int) -> PortMode {
        switch port {
        case 443: return .tls443
        case 80: return .http80
        default: return .custom
        }
    }
}

// MARK: - 远端 DNS（dns-remote）一键备选

enum RemoteDnsMode: String, CaseIterable, Codable {
    case googleDoh = "google_doh"
    case googleDohDomain = "google_doh_domain"
    case googleTcp = "google_tcp"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .googleDoh: return "Google DoH"
        case .googleDohDomain: return "dns.google"
        case .googleTcp: return "Google TCP"
        }
    }

    var detail: String {
        switch self {
        case .googleDoh:
            return "https://8.8.8.8/dns-query（SNI=dns.google，经代理隧道）。默认。"
        case .googleDohDomain:
            return "https://dns.google/dns-query（域名形式，最接近 NekoBox 默认；域名交给 Worker 解析）。"
        case .googleTcp:
            return "tcp://8.8.8.8:53（不走 TLS，DoH 被限流/握手失败时的一键备选）。"
        }
    }

    static func fromId(_ id: String?) -> RemoteDnsMode {
        guard let id = id else { return .googleDoh }
        return RemoteDnsMode(rawValue: id) ?? .googleDoh
    }
}

// MARK: - 分流规则预设

enum RoutingPreset: String, CaseIterable, Codable {
    case bypassChina = "BYPASS_CHINA"
    case chinaPlusDirect = "CHINA_PLUS_DIRECT"
    case lanOnly = "LAN_ONLY"
    case global = "GLOBAL"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bypassChina: return "绕过中国大陆（推荐）"
        case .chinaPlusDirect: return "大陆 + 常用服务直连"
        case .lanOnly: return "仅绕过局域网"
        case .global: return "全局代理"
        }
    }

    var summary: String {
        switch self {
        case .bypassChina: return "局域网 + 7456 条中国大陆 IPv4 段 + 常用国内域名直连，其余流量走代理"
        case .chinaPlusDirect: return "在「绕过中国大陆」基础上，再把 Apple / 微软 / Steam 下载等常用服务直连"
        case .lanOnly: return "私有/局域网地址直连，其余流量全部走代理"
        case .global: return "所有流量都走代理"
        }
    }

    var bypassesLan: Bool { self != .global }
    var bypassesChina: Bool { self == .bypassChina || self == .chinaPlusDirect }

    static func fromId(_ id: String?) -> RoutingPreset {
        guard let id = id else { return .bypassChina }
        return RoutingPreset(rawValue: id) ?? .bypassChina
    }
}

// MARK: - TUN 入站 TCP/IP 栈

enum TunStack: String, CaseIterable, Codable {
    case gvisor = "gvisor"
    case mixed = "mixed"
    case system = "system"

    var id: String { rawValue }

    var label: String { rawValue }

    var detail: String {
        switch self {
        case .gvisor: return "纯用户态 TCP/IP 栈（默认，推荐）—— 兼容性最稳"
        case .mixed: return "系统 TCP 栈 + gVisor UDP 栈"
        case .system: return "系统 TCP 栈转发；对系统版本敏感，仅排查用"
        }
    }

    static func fromId(_ id: String?) -> TunStack {
        guard let id = id else { return .gvisor }
        return TunStack(rawValue: id) ?? .gvisor
    }

    static func stackName(for id: String?) -> String {
        TunStack(rawValue: id ?? "")?.rawValue ?? TunStack.gvisor.rawValue
    }
}

// MARK: - 运行模式（macOS 专属：默认零密码系统代理 / 可选 TUN 全流量接管）

enum RunMode: String, CaseIterable, Codable {
    case systemProxy = "SYSTEM_PROXY"
    case tun = "TUN"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .systemProxy: return "系统代理 · mixed（免密推荐）"
        case .tun: return "TUN 模式（全流量接管）"
        }
    }

    var shortLabel: String {
        switch self {
        case .systemProxy: return "系统代理"
        case .tun: return "TUN 模式"
        }
    }

    var detail: String {
        switch self {
        case .systemProxy:
            return "在本机 \(SystemProxyDefaults.listenHost):\(SystemProxyDefaults.mixedPort) 启动 sing-box mixed 入站，并用 networksetup 设置系统 HTTP / HTTPS / SOCKS 代理。零密码提示、零 entitlements；断开或退出时自动恢复原代理设置。"
        case .tun:
            return "sing-box TUN 接管全部流量（auto_route）。启动与停止时 macOS 会通过 osascript 要求一次 Touch ID / 管理员密码。"
        }
    }

    static func fromId(_ id: String?) -> RunMode {
        guard let id = id else { return .systemProxy }
        return RunMode(rawValue: id) ?? .systemProxy
    }
}

/// 系统代理模式常量（与 sing-box 子进程的 mixed 入站绑定一致）
enum SystemProxyDefaults {
    /// 本机 mixed 入站端口（HTTP + SOCKS5 共用）
    static let mixedPort = 20808
    static let listenHost = "127.0.0.1"
}
