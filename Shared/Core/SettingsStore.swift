import Foundation

/// macOS 本地持久化：UserDefaults（设置 / 历史 / 收藏）+ Application Support 目录
/// （sing-box 配置、日志、FakeIP 缓存、系统代理备份、TUN PID）。
enum SettingsStore {

    static let defaults: UserDefaults = UserDefaults(suiteName: "com.cfst.cfnew.macos") ?? .standard

    // MARK: - 目录（~/Library/Application Support/CFNew）

    static func supportDir() -> URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let url = base.appendingPathComponent("CFNew", isDirectory: true)
        try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func configURL(flavor: String) -> URL {
        let dir = supportDir().appendingPathComponent("sing-box", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(flavor)-config.json")
    }

    static func logURL(flavor: String) -> URL {
        let dir = supportDir().appendingPathComponent("logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(flavor).log")
    }

    /// 写入某一份 sing-box 配置（flavor: main / tun / probe），返回文件 URL
    static func writeConfig(_ configJSON: String, flavor: String) -> URL? {
        let url = configURL(flavor: flavor)
        do {
            try configJSON.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    static func proxyBackupURL() -> URL {
        supportDir().appendingPathComponent("system-proxy-backup.json")
    }

    static func tunPIDURL() -> URL {
        supportDir().appendingPathComponent("tun.pid")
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
        /// v1.0.1 一次性迁移：升级后默认选中「☁️ Cloudflare 默认」（只测 CF 直连，不走 Stage-2）
        static let probeTargetV101DefaultCF = "probe_target_v101_default_cf"
        static let favoriteIps = "favorite_ips"
        static let port = "port"
        static let portMode = "port_mode"
        static let tunStack = "tun_stack"
        static let remoteDnsMode = "remote_dns_mode"
        static let useFakeIp = "use_fake_ip"
        static let history = "switch_history"
        static let runMode = "run_mode"
        static let proxyPort = "proxy_port"
        // 上次生效状态（下次启动恢复展示）
        static let lastActiveIp = "last_active_ip"
        static let lastActiveResult = "last_active_result"
        static let lastCandidatePool = "last_candidate_pool"
        static let lastOptimizeAt = "last_optimize_at"
    }

    // MARK: - 读写

    static func applyStoredSettings(to state: inout AppState) {
        let d = defaults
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
        if !d.bool(forKey: Keys.probeTargetV101DefaultCF) {
            // v1.0.1 升级迁移：v1.0.0 里默认存的是 "google"，升级后一次性切到「☁️ Cloudflare 默认」
            state.probeTarget = .cloudflare
            state.realProbeEnabled = false
            d.set(true, forKey: Keys.probeTargetV101DefaultCF)
            d.set(ProbeTarget.cloudflare.rawValue, forKey: Keys.probeTarget)
            d.set(false, forKey: Keys.realProbe)
        } else {
            state.probeTarget = ProbeTarget.fromId(d.string(forKey: Keys.probeTarget))
            if state.probeTarget == .cloudflare {
                // 保持开关与测速服务一致：Cloudflare 默认 = 只测 CF 直连（不启 Stage-2）
                state.realProbeEnabled = false
            }
        }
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
        state.runMode = RunMode.fromId(d.string(forKey: Keys.runMode))
        let savedProxyPort = d.object(forKey: Keys.proxyPort) == nil ? SystemProxyDefaults.mixedPort : d.integer(forKey: Keys.proxyPort)
        state.proxyPort = (1...65535).contains(savedProxyPort) ? savedProxyPort : SystemProxyDefaults.mixedPort
        state.switchHistory = decodeHistory(d.data(forKey: Keys.history))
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
        d.set(state.runMode.rawValue, forKey: Keys.runMode)
        d.set(state.proxyPort, forKey: Keys.proxyPort)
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

    // MARK: - 上次生效状态（仅用于展示恢复；重启后不会自动连接）

    static func restoreLastActive(into state: inout AppState) {
        let d = defaults
        if let ip = d.string(forKey: Keys.lastActiveIp), !ip.isEmpty { state.activeIp = ip }
        if let data = d.data(forKey: Keys.lastActiveResult),
           let result = try? JSONDecoder().decode(SpeedTestResult.self, from: data) {
            state.activeResult = result
            if state.activeIp.isEmpty { state.activeIp = result.ipAddress }
        }
        if let data = d.data(forKey: Keys.lastCandidatePool),
           let pool = try? JSONDecoder().decode([SpeedTestResult].self, from: data) {
            state.candidatePool = pool
        }
        state.lastOptimizeAt = d.double(forKey: Keys.lastOptimizeAt)
    }

    static func persistActiveState(from state: AppState) {
        let d = defaults
        d.set(state.activeIp, forKey: Keys.lastActiveIp)
        if let result = state.activeResult, let data = try? JSONEncoder().encode(result) {
            d.set(data, forKey: Keys.lastActiveResult)
        }
        if let data = try? JSONEncoder().encode(state.candidatePool) {
            d.set(data, forKey: Keys.lastCandidatePool)
        }
        d.set(state.lastOptimizeAt, forKey: Keys.lastOptimizeAt)
    }

    static func clampInt(_ v: Int, _ low: Int, _ high: Int) -> Int {
        min(max(v, low), high)
    }
}
