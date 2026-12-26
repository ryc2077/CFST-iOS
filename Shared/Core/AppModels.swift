import Foundation

enum VpnStatus: String, Codable {
    case disconnected = "DISCONNECTED"
    case optimizing = "OPTIMIZING"
    case connecting = "CONNECTING"
    case connected = "CONNECTED"
}

/// 切换原因（历史记录角标 + 触发来源）
enum SwitchReason: String, Codable {
    case first = "FIRST"
    case slow = "SLOW"
    case network = "NETWORK"
    case periodic = "PERIODIC"
    case manual = "MANUAL"

    var label: String {
        switch self {
        case .first: return "首次连接"
        case .slow: return "太慢了"
        case .network: return "切网"
        case .periodic: return "定时"
        case .manual: return "手动"
        }
    }
}

/// 一次 IP 切换记录（历史页展示）
struct SwitchRecord: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var timestamp: TimeInterval = Date().timeIntervalSince1970 * 1000.0
    var reason: SwitchReason = .manual
    var fromIp: String = ""
    var toIp: String = ""
    var regionCode: String = ""
    var countryCode: String = ""
    var countryName: String = ""
    var countryFlag: String = ""
    var latencyMs: Double = 0
    var downloadSpeed: Double = 0
    var packetLoss: Double = 0
    var nodeRemark: String = ""
    var networkLabel: String = ""
    var targetCountryLabel: String = ""
    var realLatencyMs: Double? = nil
    var realSpeedMBps: Double? = nil
    var probeMode: String = ""

    init() {}

    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm:ss"
        return formatter.string(from: Date(timeIntervalSince1970: timestamp / 1000.0))
    }

    var isRealMeasured: Bool {
        ProbeModes.isMeasuredMode(probeMode) && realLatencyMs != nil
    }

    var probeTargetName: String {
        if isRealMeasured { return ProbeModes.targetOf(probeMode)?.displayName ?? "Google" }
        return FavoriteIpRecord.probeTargetCF
    }

    var displayLatencyMs: Double {
        if isRealMeasured, let real = realLatencyMs, real.isFinite { return real }
        return latencyMs
    }

    var displaySpeedMBps: Double {
        if isRealMeasured { return (realSpeedMBps?.isFinite == true) ? (realSpeedMBps ?? 0) : 0 }
        if ProbeModes.isFailedMode(probeMode) { return 0 }
        return downloadSpeed
    }

    func toSpeedTestResult() -> SpeedTestResult {
        SpeedTestResult(
            id: id,
            ipAddress: toIp,
            packetsSent: 3,
            packetsReceived: 3,
            packetLoss: packetLoss,
            avgLatency: latencyMs,
            downloadSpeed: downloadSpeed,
            regionCode: regionCode,
            testTime: timestamp,
            realLatencyMs: realLatencyMs,
            realSpeedMBps: realSpeedMBps,
            probeMode: probeMode
        )
    }
}

/// 下一次定时自动优选时间；连接保持或定时关闭时返回 0（暂停/关闭）。
func nextAutoOptimizeAt(now: TimeInterval, periodicIntervalMs: Double, keepConnection: Bool) -> TimeInterval {
    (!keepConnection && periodicIntervalMs > 0) ? now + periodicIntervalMs : 0
}

/// 一次优选的全部参数（App 与 Tunnel 扩展共用；通过消息 JSON 传递）
struct OptimizeConfig: Codable {
    var testCount: Int = 100
    var pingCount: Int = 3
    var pingTimeout: Int = 600
    var maxConcurrentPings: Int = 24
    var enableDownloadTest: Bool = true
    var downloadTestCount: Int = 10
    var downloadDuration: Int = 5
    var maxConcurrentDownloads: Int = 5
    var speedLimit: Double = 0
    var latencyLimit: Double = 0
    var port: Int = 443
    var targetCountryCode: String = ""
    var ipMode: IPMode = .ipv4
    var realProbeEnabled: Bool = false
    var probeTarget: ProbeTarget = .cloudflare
    var realProbeTopN: Int = RealProbeSpec.topN

    /// 是否需要跑 Stage-2 真·代理实测（☁️ Cloudflare 默认直接跳过）
    var usesRealProbe: Bool { probeTarget.usesStage2Probe && realProbeEnabled }

    func engineConfig() -> SpeedTestEngine.TestConfig {
        var c = SpeedTestEngine.TestConfig()
        c.testCount = max(1, testCount)
        c.pingCount = max(1, pingCount)
        c.pingTimeout = max(100, pingTimeout)
        c.enableDownloadTest = enableDownloadTest
        c.downloadDurationMs = max(500, downloadDuration * 1000)
        c.speedLimit = speedLimit
        c.latencyLimit = latencyLimit
        c.port = port
        c.downloadTestCount = max(1, downloadTestCount)
        c.maxConcurrentDownloads = max(1, maxConcurrentDownloads)
        c.maxConcurrentPings = max(1, maxConcurrentPings)
        c.targetCountryCode = targetCountryCode
        return c
    }

    /// 按 `ipMode` 解析要测试的 IP 段（内置 CF 网段）
    func resolveIpRanges() -> [IpRangeParser.IpRange] {
        var lines: [String] = []
        if ipMode.includesIpv4 { lines.append(contentsOf: DefaultIpRanges.ipv4) }
        if ipMode.includesIpv6 { lines.append(contentsOf: DefaultIpRanges.ipv6) }
        var ranges: [IpRangeParser.IpRange] = []
        for line in lines {
            if let range = IpRangeParser.parseCidr(line) {
                ranges.append(range)
            }
        }
        return ranges
    }
}

/// 应用唯一 UI 状态快照（由 AppStore 驱动）
struct AppState {
    // ---- 订阅 ----
    var subscriptionUrl: String = ""
    var nodes: [CfNewNode] = []
    var selectedNodeKey: String = ""
    var isFetchingSubscription: Bool = false
    var subscriptionSummary: String = "尚未拉取订阅"
    var subscriptionWarning: String? = nil
    var parsedFormat: String = ""

    // ---- 连接 / 优选 ----
    var vpnStatus: VpnStatus = .disconnected
    var activeIp: String = ""
    var activeResult: SpeedTestResult? = nil
    var activeSince: TimeInterval = 0
    var activeNodeKey: String = ""
    var candidatePool: [SpeedTestResult] = []
    var rankingNote: String? = nil
    var isOptimizing: Bool = false
    var optimizeStage: String = ""
    var progress: SpeedTestEngine.TestProgress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "就绪")
    var lastOptimizeAt: TimeInterval = 0
    var nextAutoOptimizeAt: TimeInterval = 0
    var keepConnection: Bool = false
    var vpnError: String? = nil
    var switchHistory: [SwitchRecord] = []

    // ---- 网络 ----
    var networkLabel: String = "检测中…"

    // ---- 持久化设置 ----
    var ipMode: IPMode = .ipv4
    var targetCountryCode: String = CountryFilterOption.anyCode
    var periodicEnabled: Bool = true
    var autoOptimizeMinutes: Int = 30
    var autoOnNetworkChange: Bool = true
    var routingPreset: RoutingPreset = .bypassChina
    var customDirectRules: String = ""
    var customProxyRules: String = ""
    var testCount: Int = 100
    var pingCount: Int = 3
    var maxConcurrentPings: Int = 24
    var enableDownloadTest: Bool = true
    var downloadTestCount: Int = 10
    var downloadDuration: Int = 5
    var speedLimit: Double = 0
    var latencyLimit: Double = 0
    var realProbeEnabled: Bool = false
    var probeTarget: ProbeTarget = .cloudflare
    var favoriteIps: [FavoriteIpRecord] = []
    var portMode: PortMode = .tls443
    var port: Int = 443
    var tunStack: TunStack = .gvisor
    var remoteDnsMode: RemoteDnsMode = .googleDoh
    var useFakeIp: Bool = true

    // ---- macOS 运行模式 ----
    var runMode: RunMode = .systemProxy
    var proxyPort: Int = SystemProxyDefaults.mixedPort

    // ---- Toast ----
    var toastMessage: String? = nil
    var toastId: Int = 0

    var isConnected: Bool { vpnStatus == .connected }
    var isBusy: Bool { vpnStatus == .optimizing || vpnStatus == .connecting }
    var isActiveOrBusy: Bool { isConnected || isBusy }

    var selectedNode: CfNewNode? {
        nodes.first(where: { $0.stableKey == selectedNodeKey }) ?? nodes.first
    }

    var targetCountryOption: CountryFilterOption {
        if targetCountryCode.isEmpty { return CountryFilterOption.any }
        return CountryFilterOption(
            code: targetCountryCode,
            name: ColoCountryMapper.countryName(for: targetCountryCode),
            flag: ColoCountryMapper.flagEmoji(for: targetCountryCode)
        )
    }

    var activeCountryDisplay: String {
        guard let r = activeResult else { return "" }
        let code = r.regionCode.trimmingCharacters(in: .whitespaces).isEmpty ? "N/A" : r.regionCode
        return "\(r.countryFlag) \(r.countryName) · \(code)"
    }

    var progressFraction: Double {
        guard progress.total > 0 else { return 0 }
        return min(max(Double(progress.current) / Double(progress.total), 0), 1)
    }

    var periodicIntervalMs: Double {
        (periodicEnabled && autoOptimizeMinutes > 0) ? Double(autoOptimizeMinutes) * 60_000 : 0
    }

    /// 连接保持只拦截定时优选；切网、太慢了和手动操作必须继续运行。
    func isBlockedByKeepConnection(_ reason: SwitchReason) -> Bool {
        keepConnection && reason == .periodic
    }

    /// 定时器是否到点，且未被连接保持暂停。
    func isPeriodicOptimizationDue(_ now: TimeInterval) -> Bool {
        vpnStatus == .connected && periodicIntervalMs > 0 && nextAutoOptimizeAt > 0 &&
            now >= nextAutoOptimizeAt && !isBlockedByKeepConnection(.periodic)
    }

    /// 当前设置快照（供扩展 / 配置生成使用）
    func settingsSnapshot() -> CfNewSettings {
        CfNewSettings(
            ipMode: ipMode,
            targetCountryCode: targetCountryCode,
            portMode: portMode,
            port: port,
            tunStack: tunStack,
            remoteDnsMode: remoteDnsMode,
            useFakeIp: useFakeIp,
            routingPreset: routingPreset,
            customDirectRules: customDirectRules,
            customProxyRules: customProxyRules,
            runMode: runMode,
            proxyPort: proxyPort
        )
    }
}

/// 生成 sing-box 配置 / 测速参数所需的全部持久化设置快照
struct CfNewSettings: Codable {
    var ipMode: IPMode = .ipv4
    var targetCountryCode: String = ""
    var portMode: PortMode = .tls443
    var port: Int = 443
    var tunStack: TunStack = .gvisor
    var remoteDnsMode: RemoteDnsMode = .googleDoh
    var useFakeIp: Bool = true
    var routingPreset: RoutingPreset = .bypassChina
    var customDirectRules: String = ""
    var customProxyRules: String = ""
    var runMode: RunMode = .systemProxy
    var proxyPort: Int = SystemProxyDefaults.mixedPort

    /// 生成路由选项：内置中国 IP 段只随预设加载一次
    func routeOptions() -> SingBoxConfigBuilder.RouteOptions {
        var cidrs: [String] = []
        if routingPreset.bypassesChina {
            cidrs = RoutingRules.loadChinaCidrs()
        }
        var options = RoutingRules.buildRouteOptions(
            preset: routingPreset,
            customDirectText: customDirectRules,
            customProxyText: customProxyRules,
            chinaCidrs: cidrs,
            mtu: 9000,
            preferIpv6: ipMode == .ipv6,
            tunStack: tunStack.rawValue,
            logLevel: "info",
            remoteDnsMode: remoteDnsMode,
            useFakeIp: useFakeIp
        )
        // FakeIP 缓存写到 Application Support（TUN 进程 cwd 不是 App 目录，必须用绝对路径）
        options.cacheFilePath = SettingsStore.supportDir().appendingPathComponent("cfnew-cache.db").path
        // 双栈模式下 TUN 仍使用 sing-box 标准地址（172.19.0.1/30 + fdfe:dcba:9876::1/126），
        // IPv6 路由偏好由 preferIpv6 控制，无需改动 route。
        return options
    }

    /// 当前生效的 sing-box 配置（系统代理模式 = 本机 mixed 入站；TUN 模式 = 完整 TUN 配置）
    func buildConfigJSON(node: CfNewNode) -> String {
        let options = routeOptions()
        if runMode == .tun {
            return SingBoxConfigBuilder.buildConfigJSON(node, options: options)
        }
        return SingBoxConfigBuilder.systemProxyConfigJSON(node, options: options, mixedPort: proxyPort)
    }
}
