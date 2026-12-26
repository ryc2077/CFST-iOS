import Foundation

/// App Group 共享存储：UserDefaults（设置 / 历史 / 收藏）+ 共享文件（待应用配置、优选状态）。
/// App 进程与 PacketTunnel 扩展进程通过同一个 App Group（group.com.cfst.cfnew.ios）读写。
enum SettingsStore {

    static let appGroupId = "group.com.cfst.cfnew.ios"

    static let defaults: UserDefaults = {
        UserDefaults(suiteName: appGroupId) ?? UserDefaults.standard
    }()

    // MARK: - App Group 容器

    static func containerURL() -> URL {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) {
            return url
        }
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = fallback.appendingPathComponent("CFNewGroup", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Libbox 工作目录（basePath / workingPath / tempPath）
    static func libboxPaths(flavor: String = "tunnel") -> (base: String, working: String, temp: String) {
        let fm = FileManager.default
        let base = containerURL().appendingPathComponent("Library/Application Support/cfnew/\(flavor)", isDirectory: true)
        let working = base.appendingPathComponent("working", isDirectory: true)
        let temp = base.appendingPathComponent("temp", isDirectory: true)
        for dir in [base, working, temp] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return (base.path, working.path, temp.path)
    }

    static var pendingConfigURL: URL {
        let dir = containerURL().appendingPathComponent("Library/Application Support/cfnew", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("pending-config.json")
    }

    static var optimizeStateURL: URL {
        let dir = containerURL().appendingPathComponent("Library/Application Support/cfnew", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("optimize-state.json")
    }

    // MARK: - 待应用配置（App 写 → 扩展读）

    static func writePendingConfig(_ configJSON: String) {
        if let data = configJSON.data(using: .utf8) {
            try? data.write(to: pendingConfigURL, options: .atomic)
        }
    }

    static func readPendingConfig() -> String? {
        guard let data = try? Data(contentsOf: pendingConfigURL) else { return nil }
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.isEmpty ? nil : text
    }

    // MARK: - 优选状态文件（扩展写 → App 读）

    static func writeOptimizeState(_ state: OptimizeStateFile) {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(state) {
            try? data.write(to: optimizeStateURL, options: .atomic)
        }
    }

    static func readOptimizeState() -> OptimizeStateFile? {
        guard let data = try? Data(contentsOf: optimizeStateURL), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(OptimizeStateFile.self, from: data)
    }

    static func clearOptimizeState() {
        try? FileManager.default.removeItem(at: optimizeStateURL)
    }

    // MARK: - Keys

    private enum Keys {
        static let subUrl = "sub_url"
        static let subCache = "sub_cache"
        static let selectedNode = "selected_node_key"
        static let ipMode = "ip_mode"
        static let targetCountry = "target_country"
        static let periodicEnabled = "periodic_enabled"
        static let autoMinutes = "auto_minutes"
        static let autoOnNetwork = "auto_on_network"
        static let routingPreset = "routing_preset"
        static let customDirect = "custom_direct_rules"
        static let customProxy = "custom_proxy_rules"
        static let testCount = "test_count"
        static let pingCount = "ping_count"
        static let maxConcurrency = "max_concurrency"
        static let enableDownload = "enable_download"
        static let downloadCount = "download_count"
        static let downloadDuration = "download_duration"
        static let speedLimit = "speed_limit"
        static let latencyLimit = "latency_limit"
        static let realProbe = "real_google_probe"
        static let probeTarget = "probe_target"
        /// v1.0.2 一次性迁移标记：升级到 v1.0.2 后首次启动自动切回 `.cloudflare`
        static let probeTargetV102Migration = "probe_target_v102_default_cf"
        static let favoriteIps = "favorite_ips"
        static let port = "port"
        static let portMode = "port_mode"
        static let tunStack = "tun_stack"
        static let remoteDnsMode = "remote_dns_mode"
        static let useFakeIp = "use_fake_ip"
        static let history = "switch_history"
    }

    // MARK: - 读写

    /// 读取持久化设置到 `AppState`。
    /// 返回值：本次调用是否执行了 v1.0.2 的「默认改回 Cloudflare 直连」一次性迁移。
    @discardableResult
    static func applyStoredSettings(to state: inout AppState) -> Bool {
        let d = defaults
        var migratedProbeTarget = false
        state.subscriptionUrl = d.string(forKey: Keys.subUrl) ?? ""
        state.selectedNodeKey = d.string(forKey: Keys.selectedNode) ?? ""
        state.ipMode = IPMode.fromOrder(d.object(forKey: Keys.ipMode) == nil ? 0 : d.integer(forKey: Keys.ipMode))
        state.targetCountryCode = d.string(forKey: Keys.targetCountry) ?? CountryFilterOption.anyCode
        state.periodicEnabled = d.object(forKey: Keys.periodicEnabled) == nil ? true : d.bool(forKey: Keys.periodicEnabled)
        let minutes = d.object(forKey: Keys.autoMinutes) == nil ? 30 : d.integer(forKey: Keys.autoMinutes)
        state.autoOptimizeMinutes = (0...1440).contains(minutes) ? minutes : 30
        state.autoOnNetworkChange = d.object(forKey: Keys.autoOnNetwork) == nil ? true : d.bool(forKey: Keys.autoOnNetwork)
        state.routingPreset = RoutingPreset.fromId(d.string(forKey: Keys.routingPreset))
        state.customDirectRules = d.string(forKey: Keys.customDirect) ?? ""
        state.customProxyRules = d.string(forKey: Keys.customProxy) ?? ""
        state.testCount = clampInt(d.object(forKey: Keys.testCount) as? Int ?? 100, 1, 2000)
        state.pingCount = clampInt(d.object(forKey: Keys.pingCount) as? Int ?? 3, 1, 10)
        state.maxConcurrentPings = clampInt(d.object(forKey: Keys.maxConcurrency) as? Int ?? 24, 1, 64)
        state.enableDownloadTest = d.object(forKey: Keys.enableDownload) == nil ? true : d.bool(forKey: Keys.enableDownload)
        state.downloadTestCount = clampInt(d.object(forKey: Keys.downloadCount) as? Int ?? 10, 1, 50)
        state.downloadDuration = clampInt(d.object(forKey: Keys.downloadDuration) as? Int ?? 5, 1, 30)
        state.speedLimit = d.double(forKey: Keys.speedLimit)
        state.latencyLimit = d.double(forKey: Keys.latencyLimit)
        state.realProbeEnabled = d.object(forKey: Keys.realProbe) == nil ? true : d.bool(forKey: Keys.realProbe)
        // v1.0.2 一次性迁移：老用户（v1.0.1 及更早）升级后首次启动立即切回 Cloudflare 默认；
        // 之后用户自己选的服务照常保存/读取，不会再次被覆盖。
        if !d.bool(forKey: Keys.probeTargetV102Migration) {
            d.set(true, forKey: Keys.probeTargetV102Migration)
            d.set(ProbeTarget.cloudflare.rawValue, forKey: Keys.probeTarget)
            migratedProbeTarget = true
        }
        state.probeTarget = ProbeTarget.fromId(d.string(forKey: Keys.probeTarget))
        state.favoriteIps = FavoriteIpRecord.decodeList(from: d.data(forKey: Keys.favoriteIps))
        let savedPort = d.object(forKey: Keys.port) == nil ? 443 : d.integer(forKey: Keys.port)
        let port = (1...65535).contains(savedPort) ? savedPort : 443
        if let savedMode = d.string(forKey: Keys.portMode) {
            state.portMode = PortMode.fromId(savedMode)
        } else {
            state.portMode = PortMode.fromPort(port)
        }
        if let fixed = state.portMode.fixedPort {
            state.port = fixed
        } else {
            state.port = port
        }
        state.tunStack = TunStack.fromId(d.string(forKey: Keys.tunStack))
        state.remoteDnsMode = RemoteDnsMode.fromId(d.string(forKey: Keys.remoteDnsMode))
        state.useFakeIp = d.object(forKey: Keys.useFakeIp) == nil ? true : d.bool(forKey: Keys.useFakeIp)
        state.switchHistory = decodeHistory(d.data(forKey: Keys.history))
        return migratedProbeTarget
    }

    /// v1.0.2 迁移时清掉 v1.0.1 遗留的候选池缓存（旧池里带 Stage-2 实测/回退标签，
    /// 避免切回 Cloudflare 默认后界面还显示「真·X 实测 / 已回退到 CF 直连结果」）。
    static func clearCachedCandidatePool() {
        defaults.removeObject(forKey: "last_candidate_pool")
    }

    static func saveSettings(_ state: AppState) {
        let d = defaults
        d.set(state.subscriptionUrl, forKey: Keys.subUrl)
        d.set(state.selectedNodeKey, forKey: Keys.selectedNode)
        d.set(state.ipMode.rawValue, forKey: Keys.ipMode)
        d.set(state.targetCountryCode, forKey: Keys.targetCountry)
        d.set(state.periodicEnabled, forKey: Keys.periodicEnabled)
        d.set(state.autoOptimizeMinutes, forKey: Keys.autoMinutes)
        d.set(state.autoOnNetworkChange, forKey: Keys.autoOnNetwork)
        d.set(state.routingPreset.rawValue, forKey: Keys.routingPreset)
        d.set(state.customDirectRules, forKey: Keys.customDirect)
        d.set(state.customProxyRules, forKey: Keys.customProxy)
        d.set(state.testCount, forKey: Keys.testCount)
        d.set(state.pingCount, forKey: Keys.pingCount)
        d.set(state.maxConcurrentPings, forKey: Keys.maxConcurrency)
        d.set(state.enableDownloadTest, forKey: Keys.enableDownload)
        d.set(state.downloadTestCount, forKey: Keys.downloadCount)
        d.set(state.downloadDuration, forKey: Keys.downloadDuration)
        d.set(state.speedLimit, forKey: Keys.speedLimit)
        d.set(state.latencyLimit, forKey: Keys.latencyLimit)
        d.set(state.realProbeEnabled, forKey: Keys.realProbe)
        d.set(state.probeTarget.rawValue, forKey: Keys.probeTarget)
        d.set(state.port, forKey: Keys.port)
        d.set(state.portMode.rawValue, forKey: Keys.portMode)
        d.set(state.tunStack.rawValue, forKey: Keys.tunStack)
        d.set(state.remoteDnsMode.rawValue, forKey: Keys.remoteDnsMode)
        d.set(state.useFakeIp, forKey: Keys.useFakeIp)
    }

    static func saveFavorites(_ list: [FavoriteIpRecord]) {
        defaults.set(FavoriteIpRecord.encodeList(list), forKey: Keys.favoriteIps)
    }

    static func saveHistory(_ list: [SwitchRecord]) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: Keys.history)
        }
    }

    static func decodeHistory(_ data: Data?) -> [SwitchRecord] {
        guard let data = data, !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([SwitchRecord].self, from: data)) ?? []
    }

    static var subscriptionCache: String? {
        get { defaults.string(forKey: Keys.subCache) }
        set { defaults.set(newValue, forKey: Keys.subCache) }
    }

    static func saveSubscriptionCache(_ content: String) {
        defaults.set(content, forKey: Keys.subCache)
    }

    static func clampInt(_ v: Int, _ low: Int, _ high: Int) -> Int {
        min(max(v, low), high)
    }
}
