import Foundation
import UIKit

/// 历史测速批次
struct HistoryBatch: Identifiable, Codable {
    var id: UUID = UUID()
    let timestamp: TimeInterval
    let results: [SpeedTestResult]

    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date(timeIntervalSince1970: timestamp))
    }

    var bestResult: SpeedTestResult? {
        results.first
    }
}

/// 共享测速状态与持久化存储（iOS 12.0+，无 Combine / SwiftUI 依赖）
/// SwiftUI（iOS 16+）的 SpeedTestViewModel 与 UIKit（iOS 12–15）界面都驱动这个 Store。
final class SpeedTestStore {
    // MARK: - 回调

    /// 任意界面状态/配置变化时在主线程回调
    var onChange: (() -> Void)?
    /// 官方 IP 段更新完成（成功或失败）时在主线程回调
    var onIpListUpdate: (() -> Void)?

    private let engine = SpeedTestEngine()

    // MARK: - 内置 Cloudflare IP 段（与 Android 版保持一致）

    private let builtInIpv4Ranges = """
    173.245.48.0/20
    103.21.244.0/22
    103.22.200.0/22
    103.31.4.0/22
    141.101.64.0/18
    108.162.192.0/18
    190.93.240.0/20
    188.114.96.0/20
    197.234.240.0/22
    198.41.128.0/17
    162.158.0.0/15
    104.16.0.0/12
    172.64.0.0/17
    172.64.128.0/18
    172.64.192.0/19
    172.64.224.0/22
    172.64.229.0/24
    172.64.230.0/23
    172.64.232.0/21
    172.64.240.0/21
    172.64.248.0/21
    172.65.0.0/16
    172.66.0.0/16
    172.67.0.0/16
    131.0.72.0/22
    """

    private let builtInIpv6Ranges = """
    2400:cb00:2049::/48
    2400:cb00:f00e::/48
    2606:4700::/32
    2606:4700:10::/48
    2606:4700:130::/48
    2606:4700:3000::/48
    2606:4700:3001::/48
    2606:4700:3002::/48
    2606:4700:3003::/48
    2606:4700:3004::/48
    2606:4700:3005::/48
    2606:4700:3006::/48
    2606:4700:3007::/48
    2606:4700:3008::/48
    2606:4700:3009::/48
    2606:4700:3010::/48
    2606:4700:3011::/48
    2606:4700:3012::/48
    2606:4700:3013::/48
    2606:4700:3014::/48
    2606:4700:3015::/48
    2606:4700:3016::/48
    2606:4700:3017::/48
    2606:4700:3018::/48
    2606:4700:3019::/48
    2606:4700:3020::/48
    2606:4700:3021::/48
    2606:4700:3022::/48
    2606:4700:3023::/48
    2606:4700:3024::/48
    2606:4700:3025::/48
    2606:4700:3026::/48
    2606:4700:3027::/48
    2606:4700:3028::/48
    2606:4700:3029::/48
    2606:4700:3030::/48
    2606:4700:3031::/48
    2606:4700:3032::/48
    2606:4700:3033::/48
    2606:4700:3034::/48
    2606:4700:3035::/48
    2606:4700:3036::/48
    2606:4700:3037::/48
    2606:4700:3038::/48
    2606:4700:3039::/48
    2606:4700:a0::/48
    2606:4700:a1::/48
    2606:4700:a8::/48
    2606:4700:a9::/48
    2606:4700:a::/48
    2606:4700:b::/48
    2606:4700:c::/48
    2606:4700:d0::/48
    2606:4700:d1::/48
    2606:4700:d::/48
    2606:4700:e0::/48
    2606:4700:e1::/48
    2606:4700:e2::/48
    2606:4700:e3::/48
    2606:4700:e4::/48
    2606:4700:e5::/48
    2606:4700:e6::/48
    2606:4700:e7::/48
    2606:4700:e::/48
    2606:4700:f1::/48
    2606:4700:f2::/48
    2606:4700:f3::/48
    2606:4700:f4::/48
    2606:4700:f5::/48
    2606:4700:f::/48
    2803:f800:50::/48
    2803:f800:51::/48
    2a06:98c1:3100::/48
    2a06:98c1:3101::/48
    2a06:98c1:3102::/48
    2a06:98c1:3103::/48
    2a06:98c1:3104::/48
    2a06:98c1:3105::/48
    2a06:98c1:3106::/48
    2a06:98c1:3107::/48
    2a06:98c1:3108::/48
    2a06:98c1:3109::/48
    2a06:98c1:310a::/48
    2a06:98c1:310b::/48
    2a06:98c1:310c::/48
    2a06:98c1:310d::/48
    2a06:98c1:310e::/48
    2a06:98c1:310f::/48
    2a06:98c1:3120::/48
    2a06:98c1:3121::/48
    2a06:98c1:3122::/48
    2a06:98c1:3123::/48
    2a06:98c1:3200::/48
    2a06:98c1:50::/48
    2a06:98c1:51::/48
    2a06:98c1:54::/48
    2a06:98c1:58::/48
    """

    private enum Keys {
        static let testCount = "pref_test_count"
        static let pingCount = "pref_ping_count"
        static let maxConcurrentPings = "pref_max_concurrent_pings"
        static let enableDownloadTest = "pref_enable_download_test"
        static let downloadTestCount = "pref_download_test_count"
        static let downloadDuration = "pref_download_duration"
        static let speedLimit = "pref_speed_limit"
        static let latencyLimit = "pref_latency_limit"
        static let useIpv6 = "pref_use_ipv6"
        static let ipMode = "pref_ip_mode"
        static let enableTargetProbe = "pref_enable_target_probe"
        static let targetDomain = "pref_target_domain"
        static let targetWsPath = "pref_target_ws_path"
        static let targetCountryCode = "pref_target_country_code"
        static let sortByLatency = "pref_sort_by_latency"
        static let useSpecifiedSegments = "pref_use_specified_segments"
        static let selectedSegments = "pref_selected_segments"
        static let ipv4File = "ipv4_file_content"
        static let ipv6File = "ipv6_file_content"
        static let ipv4UpdatedAt = "ipv4_update_time"
        static let ipv6UpdatedAt = "ipv6_update_time"
        static let history = "history_records_v1"
        static let port = "pref_port"
        /// v1.2.4 极速默认值一次性迁移标记
        static let speedDefaultsV2Applied = "pref_speed_defaults_v2_applied"
    }

    private let cloudflareIpv4URL = URL(string: "https://www.cloudflare.com/ips-v4")!
    private let cloudflareIpv6URL = URL(string: "https://www.cloudflare.com/ips-v6")!
    private let defaults = UserDefaults.standard

    // MARK: - 界面状态

    private(set) var isTesting = false
    private(set) var progressCurrent = 0
    private(set) var progressTotal = 100
    private(set) var currentIp = ""
    private(set) var statusMessage = "就绪，点击「开始测速」"
    private(set) var toastMessage: String?

    private(set) var results: [SpeedTestResult] = []
    private(set) var historyBatches: [HistoryBatch] = []

    /// 用户本次测速是否主动点了「停止测速」
    private var userRequestedStop = false

    /// 结果页即时国家筛选（空字符串 = 不限国家）
    var resultFilterCountryCode: String = CountryFilterOption.anyCode {
        didSet { notifyChange() }
    }

    private(set) var isUpdatingIpList = false
    private(set) var lastIpUpdateText: String = "内置默认列表"

    // MARK: - 持久化配置

    var testCount: Int = 100 { didSet { defaults.set(testCount, forKey: Keys.testCount); notifyChange() } }
    var pingCount: Int = 3 { didSet { defaults.set(pingCount, forKey: Keys.pingCount); notifyChange() } }
    var maxConcurrentPings: Int = 24 { didSet { defaults.set(maxConcurrentPings, forKey: Keys.maxConcurrentPings); notifyChange() } }
    var enableDownloadTest: Bool = true { didSet { defaults.set(enableDownloadTest, forKey: Keys.enableDownloadTest); notifyChange() } }
    var downloadTestCount: Int = 10 { didSet { defaults.set(downloadTestCount, forKey: Keys.downloadTestCount); notifyChange() } }
    var downloadDuration: Int = 5 { didSet { defaults.set(downloadDuration, forKey: Keys.downloadDuration); notifyChange() } }
    var speedLimit: Double = 0.0 { didSet { defaults.set(speedLimit, forKey: Keys.speedLimit); notifyChange() } }
    var latencyLimit: Double = 0.0 { didSet { defaults.set(latencyLimit, forKey: Keys.latencyLimit); notifyChange() } }
    var port: Int = 443 { didSet { defaults.set(port, forKey: Keys.port); notifyChange() } }

    /// 网络协议模式：IPv4 / IPv6 / 双栈（主界面一键切换）
    var ipMode: IPMode = .ipv4 {
        didSet {
            defaults.set(ipMode.rawValue, forKey: Keys.ipMode)
            refreshAvailableSegments()
            notifyChange()
        }
    }

    /// 兼容旧接口：是否纯 IPv6 模式
    var useIpv6: Bool {
        get { return ipMode == .ipv6 }
        set { ipMode = newValue ? .ipv6 : .ipv4 }
    }

    var useSpecifiedIpSegments: Bool = false {
        didSet { defaults.set(useSpecifiedIpSegments, forKey: Keys.useSpecifiedSegments); notifyChange() }
    }
    private(set) var availableIpSegments: [String] = []
    var selectedSpecifiedIpSegments: Set<String> = [] {
        didSet {
            defaults.set(Array(selectedSpecifiedIpSegments), forKey: Keys.selectedSegments)
            notifyChange()
        }
    }

    var sortByLatency: Bool = false {
        didSet {
            defaults.set(sortByLatency, forKey: Keys.sortByLatency)
            applySorting()
            notifyChange()
        }
    }

    var enableTargetProbe: Bool = false {
        didSet { defaults.set(enableTargetProbe, forKey: Keys.enableTargetProbe); notifyChange() }
    }
    var targetDomain: String = "" {
        didSet { defaults.set(targetDomain, forKey: Keys.targetDomain); notifyChange() }
    }
    var targetWsPath: String = "" {
        didSet { defaults.set(targetWsPath, forKey: Keys.targetWsPath); notifyChange() }
    }

    /// 测速前目标国家筛选（空字符串 = 不限国家）
    var targetCountryCode: String = CountryFilterOption.anyCode {
        didSet { defaults.set(targetCountryCode, forKey: Keys.targetCountryCode); notifyChange() }
    }

    // MARK: - 计算属性

    /// 当前结果中出现的所有国家/地区统计（供结果页芯片筛选栏使用）
    var availableResultCountries: [(option: CountryFilterOption, count: Int)] {
        var counts: [String: Int] = [:]
        for item in results {
            counts[item.countryCode, default: 0] += 1
        }
        return counts
            .map { code, count in
                (
                    option: CountryFilterOption(
                        code: code,
                        name: ColoCountryMapper.countryName(for: code),
                        flag: ColoCountryMapper.flagEmoji(for: code)
                    ),
                    count: count
                )
            }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.option.code < rhs.option.code
            }
    }

    /// 经过结果页国家筛选与排序后的展示列表
    var filteredResults: [SpeedTestResult] {
        let base: [SpeedTestResult]
        if resultFilterCountryCode.isEmpty {
            base = results
        } else {
            base = results.filter { $0.countryCode == resultFilterCountryCode }
        }
        if sortByLatency {
            return base.sorted { lhs, rhs in
                if lhs.avgLatency != rhs.avgLatency { return lhs.avgLatency < rhs.avgLatency }
                return lhs.downloadSpeed > rhs.downloadSpeed
            }
        } else {
            return base.sorted { lhs, rhs in
                if lhs.downloadSpeed != rhs.downloadSpeed { return lhs.downloadSpeed > rhs.downloadSpeed }
                return lhs.avgLatency < rhs.avgLatency
            }
        }
    }

    var targetCountryOption: CountryFilterOption {
        if targetCountryCode.isEmpty { return .any }
        return CountryFilterOption(
            code: targetCountryCode,
            name: ColoCountryMapper.countryName(for: targetCountryCode),
            flag: ColoCountryMapper.flagEmoji(for: targetCountryCode)
        )
    }

    var isWsProbeActive: Bool {
        enableTargetProbe &&
            !DomainProber.cleanDomain(targetDomain).isEmpty &&
            !targetWsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isDomainProbeActive: Bool {
        enableTargetProbe && !DomainProber.cleanDomain(targetDomain).isEmpty
    }

    var progressFraction: Double {
        guard progressTotal > 0 else { return 0 }
        return min(1.0, max(0.0, Double(progressCurrent) / Double(progressTotal)))
    }

    // MARK: - Init

    init() {
        loadPreferences()
        loadHistory()
        refreshAvailableSegments()
    }

    private func loadPreferences() {
        if defaults.object(forKey: Keys.testCount) != nil {
            testCount = defaults.integer(forKey: Keys.testCount)
        }
        if defaults.object(forKey: Keys.pingCount) != nil {
            pingCount = max(1, defaults.integer(forKey: Keys.pingCount))
        }
        if defaults.object(forKey: Keys.maxConcurrentPings) != nil {
            maxConcurrentPings = max(1, defaults.integer(forKey: Keys.maxConcurrentPings))
        }
        if defaults.object(forKey: Keys.enableDownloadTest) != nil {
            enableDownloadTest = defaults.bool(forKey: Keys.enableDownloadTest)
        }
        if defaults.object(forKey: Keys.downloadTestCount) != nil {
            downloadTestCount = max(1, defaults.integer(forKey: Keys.downloadTestCount))
        }
        if defaults.object(forKey: Keys.downloadDuration) != nil {
            downloadDuration = max(1, defaults.integer(forKey: Keys.downloadDuration))
        }
        if defaults.object(forKey: Keys.speedLimit) != nil {
            speedLimit = defaults.double(forKey: Keys.speedLimit)
        }
        if defaults.object(forKey: Keys.latencyLimit) != nil {
            latencyLimit = defaults.double(forKey: Keys.latencyLimit)
        }
        if defaults.object(forKey: Keys.port) != nil {
            let savedPort = defaults.integer(forKey: Keys.port)
            port = (1...65535).contains(savedPort) ? savedPort : 443
        }
        if defaults.object(forKey: Keys.ipMode) != nil {
            ipMode = IPMode(rawValue: defaults.integer(forKey: Keys.ipMode)) ?? .ipv4
        } else {
            // 从旧版本 pref_use_ipv6 迁移
            ipMode = defaults.bool(forKey: Keys.useIpv6) ? .ipv6 : .ipv4
        }
        enableTargetProbe = defaults.bool(forKey: Keys.enableTargetProbe)
        targetDomain = defaults.string(forKey: Keys.targetDomain) ?? ""
        targetWsPath = defaults.string(forKey: Keys.targetWsPath) ?? ""
        targetCountryCode = defaults.string(forKey: Keys.targetCountryCode) ?? CountryFilterOption.anyCode
        sortByLatency = defaults.bool(forKey: Keys.sortByLatency)
        useSpecifiedIpSegments = defaults.bool(forKey: Keys.useSpecifiedSegments)
        if let savedSegs = defaults.stringArray(forKey: Keys.selectedSegments) {
            selectedSpecifiedIpSegments = Set(savedSegs)
        }

        // v1.2.4 一次性迁移：覆盖 v1.2.0–v1.2.3 保存在 UserDefaults 里的旧慢速默认值
        // （maxConcurrentPings=8 / downloadTestCount=20 / downloadDuration=10），
        // 让老用户升级后立即享受极速默认值；之后在设置里的手动修改仍正常持久化。
        if !defaults.bool(forKey: Keys.speedDefaultsV2Applied) {
            maxConcurrentPings = 24
            downloadTestCount = 10
            downloadDuration = 5
            defaults.set(true, forKey: Keys.speedDefaultsV2Applied)
        }
    }

    func resetDefaults() {
        testCount = 100
        pingCount = 3
        maxConcurrentPings = 24
        enableDownloadTest = true
        downloadTestCount = 10
        downloadDuration = 5
        speedLimit = 0.0
        latencyLimit = 0.0
        port = 443
        ipMode = .ipv4
        useSpecifiedIpSegments = false
        selectedSpecifiedIpSegments = []
        enableTargetProbe = false
        targetDomain = ""
        targetWsPath = ""
        targetCountryCode = CountryFilterOption.anyCode
        resultFilterCountryCode = CountryFilterOption.anyCode
        sortByLatency = false
        showToast("已恢复默认推荐设置")
    }

    // MARK: - IP 列表管理

    private func ipv4Text() -> String {
        return defaults.string(forKey: Keys.ipv4File) ?? builtInIpv4Ranges
    }

    private func ipv6Text() -> String {
        return defaults.string(forKey: Keys.ipv6File) ?? builtInIpv6Ranges
    }

    private func currentRawIpText() -> String {
        switch ipMode {
        case .ipv4:
            return ipv4Text()
        case .ipv6:
            return ipv6Text()
        case .dualStack:
            return ipv4Text() + "\n" + ipv6Text()
        }
    }

    func refreshAvailableSegments() {
        let raw = currentRawIpText()
        let segs = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
        availableIpSegments = segs

        let v4Time = defaults.string(forKey: Keys.ipv4UpdatedAt) ?? ""
        let v6Time = defaults.string(forKey: Keys.ipv6UpdatedAt) ?? ""
        switch ipMode {
        case .ipv4:
            lastIpUpdateText = v4Time.isEmpty ? "内置默认列表 (\(segs.count) 段)" : "IPv4 更新于 \(v4Time)"
        case .ipv6:
            lastIpUpdateText = v6Time.isEmpty ? "内置默认列表 (\(segs.count) 段)" : "IPv6 更新于 \(v6Time)"
        case .dualStack:
            if !v4Time.isEmpty && !v6Time.isEmpty {
                lastIpUpdateText = "IPv4 更新于 \(v4Time) · IPv6 更新于 \(v6Time)"
            } else if !v4Time.isEmpty {
                lastIpUpdateText = "IPv4 更新于 \(v4Time) · IPv6 内置默认"
            } else if !v6Time.isEmpty {
                lastIpUpdateText = "IPv4 内置默认 · IPv6 更新于 \(v6Time)"
            } else {
                lastIpUpdateText = "内置默认列表 (\(segs.count) 段)"
            }
        }
    }

    private func activeIpRanges() -> [IpRangeParser.IpRange] {
        let raw = currentRawIpText()
        if useSpecifiedIpSegments && !selectedSpecifiedIpSegments.isEmpty {
            let validSelected = availableIpSegments.filter { selectedSpecifiedIpSegments.contains($0) }
            if !validSelected.isEmpty {
                return IpRangeParser.parseIpFile(validSelected.joined(separator: "\n"))
            }
        }
        return IpRangeParser.parseIpFile(raw)
    }

    func updateOfficialIpRanges() {
        guard !isUpdatingIpList else { return }
        isUpdatingIpList = true
        notifyChange()

        let targets: [Bool]
        switch ipMode {
        case .ipv4: targets = [false]
        case .ipv6: targets = [true]
        case .dualStack: targets = [false, true]
        }
        updateOfficialTargets(targets, index: 0, segmentsTotal: 0, errors: [])
    }

    private func updateOfficialTargets(_ targets: [Bool], index: Int, segmentsTotal: Int, errors: [String]) {
        if index >= targets.count {
            isUpdatingIpList = false
            refreshAvailableSegments()
            let modeLabel: String
            switch ipMode {
            case .ipv4: modeLabel = "IPv4"
            case .ipv6: modeLabel = "IPv6"
            case .dualStack: modeLabel = "IPv4 + IPv6"
            }
            if errors.isEmpty {
                showToast("已更新 \(modeLabel) 官方网段（\(segmentsTotal) 段）")
            } else if segmentsTotal > 0 {
                showToast("部分更新：\(errors.joined(separator: "；"))")
            } else {
                showToast(errors.joined(separator: "；"))
            }
            notifyChange()
            onIpListUpdate?()
            return
        }

        let isIpv6Target = targets[index]
        let targetURL = isIpv6Target ? cloudflareIpv6URL : cloudflareIpv4URL
        let key = isIpv6Target ? Keys.ipv6File : Keys.ipv4File
        let timeKey = isIpv6Target ? Keys.ipv6UpdatedAt : Keys.ipv4UpdatedAt
        let label = isIpv6Target ? "IPv6" : "IPv4"

        URLSession.shared.dataTask(with: targetURL) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else { return }

                var nextSegments = segmentsTotal
                var nextErrors = errors

                if let error = error {
                    nextErrors.append("更新 \(label) 网段失败：\(error.localizedDescription)")
                } else if let data = data,
                          let http = response as? HTTPURLResponse,
                          (200...299).contains(http.statusCode),
                          let text = String(data: data, encoding: .utf8) {
                    let parsed = IpRangeParser.parseIpFile(text)
                    if parsed.isEmpty {
                        nextErrors.append("更新 \(label) 网段失败：内容为空")
                    } else {
                        self.defaults.set(text, forKey: key)
                        let formatter = DateFormatter()
                        formatter.dateFormat = "MM-dd HH:mm"
                        self.defaults.set(formatter.string(from: Date()), forKey: timeKey)
                        nextSegments += parsed.count
                    }
                } else {
                    nextErrors.append("更新 \(label) 网段失败：响应异常")
                }

                self.updateOfficialTargets(targets, index: index + 1, segmentsTotal: nextSegments, errors: nextErrors)
            }
        }.resume()
    }

    // MARK: - 测速控制

    func startSpeedTest() {
        if isTesting { return }

        let ranges = activeIpRanges()
        guard !ranges.isEmpty else {
            showToast("当前没有可用的 IP 网段")
            return
        }

        isTesting = true
        userRequestedStop = false
        results = []
        resultFilterCountryCode = CountryFilterOption.anyCode
        progressCurrent = 0
        progressTotal = testCount
        currentIp = ""
        statusMessage = "正在初始化测速..."
        notifyChange()

        let config = SpeedTestEngine.TestConfig(
            testCount: max(1, testCount),
            pingCount: max(1, pingCount),
            pingTimeout: 600,
            enableDownloadTest: enableDownloadTest,
            downloadDurationMs: max(1, downloadDuration) * 1000,
            speedLimit: speedLimit,
            latencyLimit: latencyLimit,
            port: port,
            downloadTestCount: max(1, downloadTestCount),
            maxConcurrentDownloads: 5,
            maxConcurrentPings: max(1, maxConcurrentPings),
            enableTargetProbe: enableTargetProbe,
            targetDomain: targetDomain,
            targetWsPath: targetWsPath,
            targetCountryCode: targetCountryCode
        )

        engine.startTest(
            ipRanges: ranges,
            config: config,
            onProgress: { [weak self] progress in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.progressCurrent = progress.current
                    self.progressTotal = progress.total
                    self.currentIp = progress.currentIp
                    self.statusMessage = progress.status
                    self.notifyChange()
                }
            },
            onResult: { [weak self] result in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.results.append(result)
                    self.applySorting()
                    self.notifyChange()
                }
            },
            onComplete: { [weak self] finalResults, errorMessage in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    let wasStopped = self.userRequestedStop
                    self.userRequestedStop = false
                    self.isTesting = false
                    if wasStopped {
                        // 用户主动停止：保留已完成的结果（不写入历史），状态回到可重新开始
                        if !finalResults.isEmpty {
                            self.results = finalResults
                            self.applySorting()
                            self.progressCurrent = self.progressTotal
                            self.statusMessage = "测速已停止，已保留 \(finalResults.count) 个有效节点"
                            self.currentIp = self.results.first?.ipAddress ?? ""
                        } else {
                            self.statusMessage = "测速已停止"
                            self.currentIp = ""
                        }
                        self.notifyChange()
                        return
                    }
                    if !finalResults.isEmpty {
                        self.results = finalResults
                        self.applySorting()
                        self.saveHistoryBatch(self.results)
                        let suffix = self.targetCountryCode.isEmpty
                            ? ""
                            : "（已筛选 \(self.targetCountryOption.displayLabel)）"
                        self.statusMessage = "测速完成，共 \(finalResults.count) 个有效节点\(suffix)"
                        self.currentIp = self.results.first?.ipAddress ?? ""
                    } else if let errorMessage = errorMessage {
                        self.statusMessage = errorMessage
                        self.currentIp = ""
                    } else {
                        self.statusMessage = "测速已停止或未找到符合条件的 IP"
                        self.currentIp = ""
                    }
                    self.notifyChange()
                }
            }
        )
    }

    func stopSpeedTest() {
        guard isTesting else { return }
        userRequestedStop = true
        statusMessage = "正在停止测速..."
        notifyChange()
        engine.stop()
    }

    func clearResults() {
        results = []
        resultFilterCountryCode = CountryFilterOption.anyCode
        progressCurrent = 0
        currentIp = ""
        statusMessage = "已清空结果"
        notifyChange()
    }

    func toggleSort() {
        sortByLatency.toggle()
    }

    private func applySorting() {
        if sortByLatency {
            results.sort { lhs, rhs in
                if lhs.avgLatency != rhs.avgLatency { return lhs.avgLatency < rhs.avgLatency }
                return lhs.downloadSpeed > rhs.downloadSpeed
            }
        } else {
            results.sort { lhs, rhs in
                if lhs.downloadSpeed != rhs.downloadSpeed { return lhs.downloadSpeed > rhs.downloadSpeed }
                return lhs.avgLatency < rhs.avgLatency
            }
        }
    }

    // MARK: - 剪贴板与 CSV 导出

    func copyIp(_ ip: String) {
        UIPasteboard.general.string = ip
        showToast("已复制：\(ip)")
    }

    func copyBestIp() {
        guard let best = filteredResults.first else {
            showToast("暂无可复制的结果")
            return
        }
        UIPasteboard.general.string = best.ipAddress
        showToast("已复制最佳 IP：\(best.countryFlag) \(best.ipAddress)")
    }

    func exportCsvFile() -> URL? {
        guard !filteredResults.isEmpty else { return nil }
        var lines: [String] = [SpeedTestResult.csvHeader]
        for item in filteredResults {
            lines.append(item.toCsvString())
        }
        let csvContent = "\u{FEFF}" + lines.joined(separator: "\n")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let fileName = "cfst_results_\(formatter.string(from: Date())).csv"
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try csvContent.write(to: tempURL, atomically: true, encoding: .utf8)
            return tempURL
        } catch {
            showToast("导出 CSV 失败：\(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - 历史记录

    private func loadHistory() {
        guard let data = defaults.data(forKey: Keys.history) else { return }
        if let decoded = try? JSONDecoder().decode([HistoryBatch].self, from: data) {
            historyBatches = decoded
        }
    }

    private func saveHistoryBatch(_ batchResults: [SpeedTestResult]) {
        guard !batchResults.isEmpty else { return }
        let batch = HistoryBatch(timestamp: Date().timeIntervalSince1970, results: batchResults)
        historyBatches.insert(batch, at: 0)
        if historyBatches.count > 30 {
            historyBatches = Array(historyBatches.prefix(30))
        }
        persistHistory()
    }

    private func persistHistory() {
        if let encoded = try? JSONEncoder().encode(historyBatches) {
            defaults.set(encoded, forKey: Keys.history)
        }
    }

    func clearHistory() {
        historyBatches = []
        defaults.removeObject(forKey: Keys.history)
        showToast("已清空历史记录")
    }

    func deleteHistoryBatch(_ batch: HistoryBatch) {
        historyBatches.removeAll { $0.id == batch.id }
        persistHistory()
        notifyChange()
    }

    // MARK: - Toast

    func showToast(_ message: String) {
        toastMessage = message
        notifyChange()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self else { return }
            if self.toastMessage == message {
                self.toastMessage = nil
                self.notifyChange()
            }
        }
    }

    // MARK: - Change notification

    private func notifyChange() {
        if Thread.isMainThread {
            onChange?()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.onChange?()
            }
        }
    }
}
