import Foundation

/// v1.0.8 综合评分排位（速度 + 延迟 + 丢包），v1.0.12 起支持双阶段真·实测结果。
///
/// 1) 硬性分层（死 IP 绝不压过有速度的 IP）：
///    - Tier 1：downloadSpeed > 0 且已知机房（regionCode 非空且 != "N/A"）
///    - Tier 2：downloadSpeed > 0 且机房未知（N/A）
///    - Tier 3：downloadSpeed <= 0 且已知机房
///    - Tier 4：downloadSpeed <= 0 且机房未知
/// 2) 同层内按综合分（0..100）从高到低，再按延迟升序、速度降序、id 兜底：
///    - 速度分（0..60）：`60 * ln(1 + v) / ln(1 + 15)`，15 MB/s 封顶
///    - 延迟分（0..30）：50ms 满分 30，350ms 及以上 0 分，线性
///    - 稳定性分（0..10）：`10 * (1 - packetLoss / 100)`
///    - 有速度的 IP 显示分至少 1 分；0 速 IP 显示 0 分（徽标「0速」）
/// 3) 若全部候选都没有下载测速：回退为纯延迟升序，并给出诚实提示。
enum IpRanker {

    static let speedMax = 60.0
    static let latencyMax = 30.0
    static let stabilityMax = 10.0
    static let speedReferenceMBps = 15.0
    static let latencyBestMs = 50.0
    static let latencyWorstMs = 350.0

    static let rankingRuleText = "最优判定：有速度优先 + 综合分（速度 60% · 延迟 30% · 稳定性 10%）"
    /// v1.0.2：Cloudflare 默认直连测速的规则说明（不涉及 Stage-2 实测/回退）
    static let cfDirectRankingRuleText = "CF 直连判定：有速度优先 + 综合分（速度 60% · 延迟 30% · 稳定性 10%）"
    static let fallbackNotice = "候选 IP 均无下载测速，已按延迟兜底"
    static let fallbackNoticeNoDownloadTest = "未启用下载测速，已按延迟兜底"
    static let realProbeFallbackNotice = "真·Google 实测均未通过，已回退到 CF 直连结果"

    private static let unknownColo = "N/A"

    static func realRankingRuleText(_ targetName: String) -> String {
        "真·\(targetName) 实测：优先有 \(targetName) 下载速度 + 综合分（速度 60% · \(targetName) 延迟 30% · 稳定性 10%）"
    }

    static func realProbeFallbackNotice(_ targetName: String) -> String {
        "真·\(targetName) 实测均未通过，已回退到 CF 直连结果"
    }

    static func rankingRuleText(_ target: ProbeTarget) -> String {
        target.runsStage2Probe ? realRankingRuleText(target.displayName) : cfDirectRankingRuleText
    }

    static func isKnownColo(_ regionCode: String) -> Bool {
        let code = regionCode.trimmingCharacters(in: .whitespaces).uppercased()
        return !code.isEmpty && code != unknownColo
    }

    static func speedComponent(_ speedMBps: Double) -> Double {
        guard speedMBps.isFinite, speedMBps > 0 else { return 0 }
        let ratio = log(1.0 + speedMBps) / log(1.0 + speedReferenceMBps)
        return speedMax * min(max(ratio, 0), 1)
    }

    static func latencyComponent(_ avgLatencyMs: Double) -> Double {
        if avgLatencyMs.isNaN { return 0 }
        let span = latencyWorstMs - latencyBestMs
        return latencyMax * min(max((latencyWorstMs - avgLatencyMs) / span, 0), 1)
    }

    static func stabilityComponent(_ packetLossPercent: Double) -> Double {
        if packetLossPercent.isNaN { return 0 }
        return stabilityMax * min(max(1.0 - (packetLossPercent / 100.0), 0), 1)
    }

    static func rawScore(downloadSpeedMBps: Double, avgLatencyMs: Double, packetLossPercent: Double) -> Double {
        guard downloadSpeedMBps.isFinite, downloadSpeedMBps > 0 else { return 0 }
        let total = speedComponent(downloadSpeedMBps) + latencyComponent(avgLatencyMs) + stabilityComponent(packetLossPercent)
        return min(max(total, 0), 100)
    }

    static func rawScore(_ result: SpeedTestResult) -> Double {
        if result.isRealMeasured {
            return rawScore(
                downloadSpeedMBps: result.realSpeedMBps ?? 0,
                avgLatencyMs: result.realLatencyMs ?? result.avgLatency,
                packetLossPercent: result.packetLoss
            )
        }
        if ProbeModes.isFailedMode(result.probeMode) { return 0 }
        return rawScore(downloadSpeedMBps: result.downloadSpeed, avgLatencyMs: result.avgLatency, packetLossPercent: result.packetLoss)
    }

    static func scoreOf(downloadSpeedMBps: Double, avgLatencyMs: Double, packetLossPercent: Double) -> Int {
        guard downloadSpeedMBps.isFinite, downloadSpeedMBps > 0 else { return 0 }
        let value = Int(rawScore(downloadSpeedMBps: downloadSpeedMBps, avgLatencyMs: avgLatencyMs, packetLossPercent: packetLossPercent).rounded())
        return min(max(value, 1), 100)
    }

    static func score(_ result: SpeedTestResult) -> Int {
        if result.isRealMeasured {
            return scoreOf(
                downloadSpeedMBps: result.realSpeedMBps ?? 0,
                avgLatencyMs: result.realLatencyMs ?? result.avgLatency,
                packetLossPercent: result.packetLoss
            )
        }
        if ProbeModes.isFailedMode(result.probeMode) { return 0 }
        return scoreOf(downloadSpeedMBps: result.downloadSpeed, avgLatencyMs: result.avgLatency, packetLossPercent: result.packetLoss)
    }

    static func tierOf(downloadSpeedMBps: Double, regionCode: String) -> Int {
        let hasSpeed = downloadSpeedMBps.isFinite && downloadSpeedMBps > 0
        let known = isKnownColo(regionCode)
        if hasSpeed && known { return 1 }
        if hasSpeed { return 2 }
        if known { return 3 }
        return 4
    }

    static func tier(_ result: SpeedTestResult) -> Int {
        tierOf(downloadSpeedMBps: result.downloadSpeed, regionCode: result.regionCode)
    }

    /// 是否存在通过 Stage-2 真·实测的候选
    static func isRealGoogleMode(_ results: [SpeedTestResult]) -> Bool {
        results.contains(where: { $0.isRealMeasured })
    }

    /// 当前结果中通过 Stage-2 真·实测的目标服务
    static func measuredTarget(_ results: [SpeedTestResult]) -> ProbeTarget? {
        results.first(where: { $0.isRealMeasured })?.probeTarget
    }

    /// 整批 Stage-2 实测均未通过 → 引擎已回退到 Stage-1 CF 直连结果
    static func isRealProbeFallback(_ results: [SpeedTestResult]) -> Bool {
        !results.isEmpty && results.allSatisfy { $0.probeMode == SpeedTestResult.probeModeFallback }
    }

    /// 真·实测模式下的硬性分层（1→6，数值越小越优先）
    static func realGoogleTier(_ result: SpeedTestResult) -> Int {
        let known = isKnownColo(result.regionCode)
        let realSpeed = result.realSpeedMBps?.isFinite == true ? (result.realSpeedMBps ?? 0) : 0
        let hasRealSpeed = result.isRealMeasured && realSpeed > 0
        if hasRealSpeed && known { return 1 }
        if hasRealSpeed { return 2 }
        if !result.wasRealProbed { return known ? 3 : 4 }
        return known ? 5 : 6
    }

    static func hasWorkingSpeed(_ results: [SpeedTestResult]) -> Bool {
        if isRealGoogleMode(results) {
            return results.contains(where: { $0.isRealMeasured && ($0.realSpeedMBps ?? 0).isFinite && ($0.realSpeedMBps ?? 0) > 0 })
        }
        return results.contains(where: { $0.downloadSpeed.isFinite && $0.downloadSpeed > 0 })
    }

    static func isDeadSpeed(_ result: SpeedTestResult) -> Bool {
        !result.effectiveSpeedMBps.isFinite || result.effectiveSpeedMBps <= 0
    }

    static func isLatencyFallback(_ results: [SpeedTestResult]) -> Bool {
        !results.isEmpty && !isRealGoogleMode(results) && !hasWorkingSpeed(results)
    }

    static func sort(_ results: [SpeedTestResult]) -> [SpeedTestResult] {
        if results.count <= 1 { return results }
        if isRealGoogleMode(results) { return sortByRealGoogle(results) }
        if hasWorkingSpeed(results) {
            return results.sorted { a, b in
                let ta = tier(a), tb = tier(b)
                if ta != tb { return ta < tb }
                let sa = rawScore(a), sb = rawScore(b)
                if sa != sb { return sa > sb }
                if a.avgLatency != b.avgLatency { return a.avgLatency < b.avgLatency }
                if a.downloadSpeed != b.downloadSpeed { return a.downloadSpeed > b.downloadSpeed }
                return a.id < b.id
            }
        }
        return results.sorted { a, b in
            if a.avgLatency != b.avgLatency { return a.avgLatency < b.avgLatency }
            let ta = tier(a), tb = tier(b)
            if ta != tb { return ta < tb }
            if a.packetLoss != b.packetLoss { return a.packetLoss < b.packetLoss }
            if a.downloadSpeed != b.downloadSpeed { return a.downloadSpeed > b.downloadSpeed }
            return a.id < b.id
        }
    }

    private static func sortByRealGoogle(_ results: [SpeedTestResult]) -> [SpeedTestResult] {
        results.sorted { a, b in
            let ta = realGoogleTier(a), tb = realGoogleTier(b)
            if ta != tb { return ta < tb }
            let sa = rawScore(a), sb = rawScore(b)
            if sa != sb { return sa > sb }
            if a.effectiveLatencyMs != b.effectiveLatencyMs { return a.effectiveLatencyMs < b.effectiveLatencyMs }
            if a.effectiveSpeedMBps != b.effectiveSpeedMBps { return a.effectiveSpeedMBps > b.effectiveSpeedMBps }
            return a.id < b.id
        }
    }

    static func rank(_ results: [SpeedTestResult]) -> [SpeedTestResult] { sort(results) }

    static func best(_ results: [SpeedTestResult]) -> SpeedTestResult? { sort(results).first }

    /// 候选池卡片徽标：有速度显示「56分」，0 速显示「0速」
    static func badgeText(_ result: SpeedTestResult) -> String {
        isDeadSpeed(result) ? "0速" : "\(score(result))分"
    }

    /// 当前使用 IP 的徽标：有速度显示「综合 56 分」，0 速显示「无测速」
    static func activeBadgeText(_ result: SpeedTestResult) -> String {
        isDeadSpeed(result) ? "无测速" : "综合 \(score(result)) 分"
    }

    static func googleChipText(_ result: SpeedTestResult?) -> String? {
        (result?.isGoogleMeasured == true) ? "Google 实测" : nil
    }

    static func realChipText(_ result: SpeedTestResult?) -> String? {
        guard let result = result else { return nil }
        if result.isRealMeasured { return result.probeLabel }
        // v1.0.2：CF 直连结果给一个干净的「CF 直连」胶囊（不冒充实测，也不写「回退」）
        if result.isCfDirectResult { return FavoriteIpRecord.probeTargetCF }
        return nil
    }

    static func fallbackNotice(downloadTestEnabled: Bool) -> String {
        downloadTestEnabled ? fallbackNotice : fallbackNoticeNoDownloadTest
    }
}
