import Foundation

/// 测速结果数据模型（含国旗、国家名、CSV 导出，与 Android CFNew 优选 v1.0.13 对齐）。
struct SpeedTestResult: Codable, Equatable, Identifiable, Comparable {
    var id: String = UUID().uuidString
    var ipAddress: String
    var packetsSent: Int
    var packetsReceived: Int
    var packetLoss: Double       // 丢包率 (0.00 - 100.00)
    var avgLatency: Double       // 平均延迟 (ms)
    var downloadSpeed: Double    // 下载速度 (MB/s)
    var regionCode: String       // Cloudflare Colo 三字码 (如 HKG / SJC / NRT)
    var testTime: TimeInterval   // Unix 时间戳（毫秒）

    /// v1.0.12 双阶段真·实测（Stage 2 经真实节点 VLESS/Trojan WS 走完整链路）：
    /// - `realLatencyMs`：目标延迟 RTT (ms)，未通过为 nil
    /// - `realSpeedMBps`：经真实节点下载的真实速率 (MB/s)，未通过为 0.0
    /// - `probeMode`："" 未实测 / "<target.id>" 实测通过 / "<target.id>-failed" 实测未通过 / "fallback" 整批回退 CF
    var realLatencyMs: Double? = nil
    var realSpeedMBps: Double? = nil
    var probeMode: String = ""

    init(
        id: String = UUID().uuidString,
        ipAddress: String,
        packetsSent: Int,
        packetsReceived: Int,
        packetLoss: Double,
        avgLatency: Double,
        downloadSpeed: Double,
        regionCode: String,
        testTime: TimeInterval = Date().timeIntervalSince1970 * 1000.0,
        realLatencyMs: Double? = nil,
        realSpeedMBps: Double? = nil,
        probeMode: String = ""
    ) {
        self.id = id
        self.ipAddress = ipAddress
        self.packetsSent = packetsSent
        self.packetsReceived = packetsReceived
        self.packetLoss = packetLoss
        self.avgLatency = avgLatency
        self.downloadSpeed = downloadSpeed
        self.regionCode = regionCode
        self.testTime = testTime
        self.realLatencyMs = realLatencyMs
        self.realSpeedMBps = realSpeedMBps
        self.probeMode = probeMode
    }

    enum CodingKeys: String, CodingKey {
        case id, ipAddress, packetsSent, packetsReceived, packetLoss, avgLatency
        case downloadSpeed, regionCode, testTime, realLatencyMs, realSpeedMBps, probeMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawId = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        id = rawId.isEmpty ? UUID().uuidString : rawId
        ipAddress = try c.decodeIfPresent(String.self, forKey: .ipAddress) ?? ""
        packetsSent = try c.decodeIfPresent(Int.self, forKey: .packetsSent) ?? 0
        packetsReceived = try c.decodeIfPresent(Int.self, forKey: .packetsReceived) ?? 0
        packetLoss = try c.decodeIfPresent(Double.self, forKey: .packetLoss) ?? 0
        avgLatency = try c.decodeIfPresent(Double.self, forKey: .avgLatency) ?? 0
        downloadSpeed = try c.decodeIfPresent(Double.self, forKey: .downloadSpeed) ?? 0
        regionCode = try c.decodeIfPresent(String.self, forKey: .regionCode) ?? ""
        testTime = try c.decodeIfPresent(TimeInterval.self, forKey: .testTime) ?? Date().timeIntervalSince1970 * 1000.0
        realLatencyMs = try c.decodeIfPresent(Double.self, forKey: .realLatencyMs)
        realSpeedMBps = try c.decodeIfPresent(Double.self, forKey: .realSpeedMBps)
        probeMode = try c.decodeIfPresent(String.self, forKey: .probeMode) ?? ""
    }

    // MARK: - 真·实测语义（与 Android SpeedTestResult.kt 一致）

    static let probeModeGoogle = "google"
    static let probeModeGoogleFailed = "google-failed"
    static let probeModeFallback = "fallback"

    var probeTarget: ProbeTarget? {
        ProbeModes.targetOf(probeMode)
    }

    var isRealMeasured: Bool {
        ProbeModes.isMeasuredMode(probeMode)
    }

    var isRealProbeFailed: Bool {
        ProbeModes.isFailedMode(probeMode)
    }

    var wasRealProbed: Bool {
        isRealMeasured || isRealProbeFailed
    }

    /// v1.0.2：是否为 Stage-1 Cloudflare 边缘直连测速结果（未跑 Stage-2，或 Stage-2 整批回退 CF）
    var isCfDirectResult: Bool {
        probeMode.isEmpty || probeMode == SpeedTestResult.probeModeFallback
    }

    var isGoogleMeasured: Bool {
        probeMode == SpeedTestResult.probeModeGoogle
    }

    var hasRealMetrics: Bool {
        guard isRealMeasured, let real = realLatencyMs else { return false }
        return real.isFinite && real > 0
    }

    var probeLabel: String? {
        if isRealMeasured { return probeTarget?.measuredLabel ?? "实测" }
        return nil
    }

    var probeTargetName: String {
        if isRealMeasured { return probeTarget?.displayName ?? ProbeTarget.google.displayName }
        return FavoriteIpRecord.probeTargetCF
    }

    /// 展示 / 排序用的延迟：真·实测通过时用 realLatencyMs，否则回退 Stage-1 CF 直连延迟
    var effectiveLatencyMs: Double {
        if isRealMeasured, let real = realLatencyMs, real.isFinite { return real }
        return avgLatency
    }

    /// 展示 / 排序用的下载速度：真·实测通过时用 realSpeedMBps，实测未通过为 0，否则回退 Stage-1 CF 直连速度
    var effectiveSpeedMBps: Double {
        if isRealMeasured { return (realSpeedMBps?.isFinite == true) ? (realSpeedMBps ?? 0) : 0 }
        if isRealProbeFailed { return 0 }
        return downloadSpeed
    }

    var countryInfo: ColoCountryInfo { ColoCountryMapper.info(for: regionCode) }
    var countryCode: String { countryInfo.countryCode }
    var countryFlag: String { countryInfo.flag }
    var countryName: String { countryInfo.countryName }

    var regionDisplayLabel: String {
        let code = regionCode.trimmingCharacters(in: .whitespaces).isEmpty ? "N/A" : regionCode.uppercased()
        return "\(countryFlag) \(code)"
    }

    /// 排序规则：先按丢包率升序，再按延迟升序，最后按下载速度降序
    static func < (lhs: SpeedTestResult, rhs: SpeedTestResult) -> Bool {
        if lhs.packetLoss != rhs.packetLoss { return lhs.packetLoss < rhs.packetLoss }
        if lhs.avgLatency != rhs.avgLatency { return lhs.avgLatency < rhs.avgLatency }
        return lhs.downloadSpeed > rhs.downloadSpeed
    }

    var testTimeFormatted: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date(timeIntervalSince1970: testTime / 1000.0))
    }

    func toCsvString() -> String {
        let lossStr = String(format: "%.2f", packetLoss)
        let latencyStr = String(format: "%.2f", avgLatency)
        let speedStr = String(format: "%.2f", downloadSpeed)
        return "\(ipAddress),\(packetsSent),\(packetsReceived),\(lossStr),\(latencyStr),\(speedStr),\(regionCode),\(countryCode),\(countryFlag) \(countryName),\(testTimeFormatted)"
    }

    static var csvHeader: String {
        "IP 地址,已发送,已接收,丢包率,平均延迟(ms),下载速度(MB/s),机房代码,国家代码,国家/地区,测试时间"
    }

    static func round2(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}
