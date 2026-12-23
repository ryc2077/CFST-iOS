import Foundation

/// 网络协议模式（主界面一键切换，持久化到 UserDefaults）
enum IPMode: Int, CaseIterable, Codable {
    case ipv4 = 0
    case ipv6 = 1
    case dualStack = 2

    /// 分段/胶囊按钮上的短标题
    var title: String {
        switch self {
        case .ipv4: return "IPv4"
        case .ipv6: return "IPv6"
        case .dualStack: return "双栈"
        }
    }

    /// 完整说明
    var detail: String {
        switch self {
        case .ipv4: return "仅测试 IPv4 网段"
        case .ipv6: return "仅测试 IPv6 网段"
        case .dualStack: return "IPv4 与 IPv6 网段各采样一半节点"
        }
    }

    var includesIpv4: Bool {
        return self == .ipv4 || self == .dualStack
    }

    var includesIpv6: Bool {
        return self == .ipv6 || self == .dualStack
    }
}
