import Foundation

/// v1.0.13：多服务真实探测目标预置（Stage-2 双阶段真·实测）。
///
/// 每个预置包含：
/// - `latencyUrl`：轻量静态延迟探测 URL（经候选 CF IP → Worker → Exit ProxyIP → 目标源站 的完整 TLS+HTTP 往返）
/// - `latencyAcceptedCodes`：只接受实测过的真实源站响应码，**不接受 403**（Cloudflare 机器人质询页不能当作服务可达）
/// - `downloadUrl`：下载测速复用已验证的 Google CDN 高速资产（`Range: bytes=0-10485759`，206）
enum ProbeTarget: String, CaseIterable, Codable, Identifiable {
    /// v1.0.2：Cloudflare 默认直连测速（第一项 & 默认项；只跑 Stage-1，不启动临时代理二次探测）
    case cloudflare = "cloudflare"
    case google
    case youtube
    case x
    case github
    case telegram
    case chatgpt

    var id: String { rawValue }

    static let defaultTarget: ProbeTarget = .cloudflare

    /// 是否走 Stage-2 双阶段真·实测（经临时 sing-box 代理二次探测）。
    /// `Cloudflare 默认` 只做 Stage-1 CF 边缘直连延迟 + 下载测速，跳过 Stage-2。
    var runsStage2Probe: Bool { self != .cloudflare }

    var displayName: String {
        switch self {
        case .cloudflare: return "Cloudflare 默认"
        case .google: return "Google"
        case .youtube: return "YouTube"
        case .x: return "X"
        case .github: return "GitHub"
        case .telegram: return "Telegram"
        case .chatgpt: return "ChatGPT"
        }
    }

    /// 测速服务胶囊上的短显示名（单行不换行）：`CF 默认`
    var pillName: String {
        self == .cloudflare ? "CF 默认" : displayName
    }

    var emoji: String {
        switch self {
        case .cloudflare: return "☁️"
        case .google: return "🔍"
        case .youtube: return "▶️"
        case .x: return "𝕏"
        case .github: return "🐙"
        case .telegram: return "✈️"
        case .chatgpt: return "🤖"
        }
    }

    var descriptionText: String {
        switch self {
        case .cloudflare: return "仅测 CF 边缘直连延迟与下载速度（最快）"
        default: return "测 \(displayName) 连通与速度"
        }
    }

    /// 设置页 / 菜单里的完整副标题
    var subtitleText: String {
        switch self {
        case .cloudflare: return "仅测 Cloudflare 边缘直连延迟与下载速度（最快，不启动临时代理二次探测）"
        default: return "延迟探测 \(latencyUrl)"
        }
    }

    /// 设置页选择行标题
    var settingsTitle: String {
        switch self {
        case .cloudflare: return "\(emoji) \(displayName)"
        default: return "\(emoji) \(displayName) · \(descriptionText)"
        }
    }

    /// 是否 Cloudflare 直连测速（非 Stage-2 服务实测）
    var isDirectOnly: Bool { !runsStage2Probe }

    /// Stage-2 延迟探测 URL（Cloudflare 默认不使用）
    var latencyUrl: String {
        switch self {
        case .cloudflare: return ""
        case .google: return "https://www.google.com/generate_204"
        case .youtube: return "https://www.youtube.com/generate_204"
        case .x: return "https://x.com/robots.txt"
        case .github: return "https://github.com/favicon.ico"
        case .telegram: return "https://telegram.org/favicon.ico"
        case .chatgpt: return "https://chatgpt.com/robots.txt"
        }
    }

    /// 该 URL 的合法 HTTP 响应码（只接受真实源站响应，不接受 403 质询）
    var latencyAcceptedCodes: Set<Int> {
        switch self {
        case .cloudflare: return []
        case .google, .youtube: return [204]
        case .x, .github, .telegram, .chatgpt: return [200]
        }
    }

    var downloadUrl: String { ProbeTargetDefaults.downloadUrl }
    var downloadRangeHeader: String { ProbeTargetDefaults.downloadRangeHeader }
    var downloadMaxBytes: Int64 { ProbeTargetDefaults.downloadMaxBytes }
    var downloadAcceptedCodes: Set<Int> { [200, 206] }

    /// 候选卡片上的短徽标（如 "CF" / "G" / "YT" / "X"）
    var tileBadge: String {
        switch self {
        case .cloudflare: return "CF"
        case .google: return "G"
        case .youtube: return "YT"
        case .x: return "X"
        case .github: return "GH"
        case .telegram: return "TG"
        case .chatgpt: return "GPT"
        }
    }

    /// 实测通过时写入 SpeedTestResult.probeMode 的值（如 "google" / "x"）
    var probeMode: String { id }

    /// 实测未通过时写入 SpeedTestResult.probeMode 的值（如 "google-failed" / "x-failed"）
    var failedProbeMode: String { id + ProbeModes.failedSuffix }

    /// 实测标签：如 "Google 实测" / "X 实测"；Cloudflare 默认不跑 Stage-2，显示 "CF 直连"
    var measuredLabel: String { runsStage2Probe ? "\(displayName) 实测" : "CF 直连" }

    /// 整批 Stage-2 实测均未通过时的诚实提示
    var fallbackNotice: String { "真·\(displayName) 实测均未通过，已回退到 CF 直连结果" }

    /// 进度文案：如 "真·X 实测 (3/8)…"
    func progressText(done: Int, total: Int) -> String {
        "真·\(displayName) 实测 (\(done)/\(total))…"
    }

    func isAcceptedLatencyCode(_ code: Int) -> Bool {
        latencyAcceptedCodes.contains(code)
    }

    static func fromId(_ id: String?) -> ProbeTarget {
        fromIdOrNil(id) ?? defaultTarget
    }

    static func fromIdOrNil(_ id: String?) -> ProbeTarget? {
        guard let key = id?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !key.isEmpty else {
            return nil
        }
        return ProbeTarget(rawValue: key)
    }

    /// 按收藏记录里保存的展示名解析（"Google" / "X" / "CF 直连" → nil）
    static func fromDisplayName(_ name: String?) -> ProbeTarget? {
        guard let key = name?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
            return nil
        }
        let lower = key.lowercased()
        if lower == "cf 默认" || lower == "cf直连" || lower == "cf 直连" {
            return .cloudflare
        }
        return ProbeTarget.allCases.first { $0.displayName.lowercased() == lower || $0.id == lower }
    }

    /// 按 probeMode 解析（通过或未通过都返回；空 / fallback / 未知返回 nil）
    static func fromProbeMode(_ mode: String) -> ProbeTarget? {
        ProbeModes.targetOf(mode)
    }
}

/// v1.0.13：多目标探测的公共默认值（统一复用已验证的 Google CDN Range 下载资产）
enum ProbeTargetDefaults {
    static let downloadUrl = "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"
    static let downloadRangeHeader = "bytes=0-10485759"
    static let downloadMaxBytes: Int64 = 10 * 1024 * 1024
}

/// probeMode 字符串的解析规则（兼容 "google" / "google-failed" / "fallback" / ""）
enum ProbeModes {
    static let fallback = "fallback"
    static let failedSuffix = "-failed"

    static func isFailedMode(_ mode: String) -> Bool {
        mode.hasSuffix(failedSuffix)
    }

    static func isMeasuredMode(_ mode: String) -> Bool {
        guard mode.isEmpty == false, mode != fallback, !isFailedMode(mode),
              let target = ProbeTarget.fromIdOrNil(mode) else { return false }
        // v1.0.2：`cloudflare` 只做 CF 直连测速，永不算 Stage-2 真·实测
        return target.runsStage2Probe
    }

    static func targetOf(_ mode: String) -> ProbeTarget? {
        if mode.isEmpty || mode == fallback { return nil }
        let base = isFailedMode(mode) ? String(mode.dropLast(failedSuffix.count)) : mode
        guard let target = ProbeTarget.fromIdOrNil(base), target.runsStage2Probe else { return nil }
        return target
    }
}

/// Stage-2 真·实测规格常量（与 Android RealGoogleProbeSpec 完全一致）
enum RealProbeSpec {
    /// 快筛后进入 Stage-2 的候选数量
    static let topN = 8
    /// Stage-2 并发数（有界）
    static let concurrency = 3
    static let downloadCapMs = 4000
    static let zeroByteTimeoutMs = 2500
    static let latencyTimeoutMs = 3500
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
}
