import Foundation

/// 单个候选的 Stage-2 真·实测结果
struct RealProbeOutcome {
    /// 目标延迟 RTT (ms)；nil = 目标不可达（未通过）
    let latencyMs: Double?
    /// 经真实节点下载目标资产的速率 (MB/s)；未通过为 0.0
    let speedMBps: Double

    var passed: Bool { latencyMs != nil }

    static let failed = RealProbeOutcome(latencyMs: nil, speedMBps: 0.0)
}

/// Stage-2 的纯逻辑（候选挑选 + 结果合并 + 整批失败回退），与 Android RealGoogleStage 一致。
enum RealGoogleStage {

    /// 从 Stage-1 结果里挑出进入 Stage-2 的候选：「已知机房（有效 colo）优先，其次延迟升序」取前 topN 个
    static func selectTopCandidates(_ results: [SpeedTestResult], topN: Int = RealProbeSpec.topN) -> [SpeedTestResult] {
        if topN <= 0 { return [] }
        return Array(
            results.sorted { a, b in
                let ka = IpRanker.isKnownColo(a.regionCode) ? 0 : 1
                let kb = IpRanker.isKnownColo(b.regionCode) ? 0 : 1
                if ka != kb { return ka < kb }
                if a.avgLatency != b.avgLatency { return a.avgLatency < b.avgLatency }
                if a.downloadSpeed != b.downloadSpeed { return a.downloadSpeed > b.downloadSpeed }
                return a.id < b.id
            }.prefix(topN)
        )
    }

    /// 把 Stage-2 结果合并回 Stage-1 列表（返回新列表）：
    /// - 入选且通过的候选：写入 realLatencyMs / realSpeedMBps，probeMode = target.id
    /// - 入选但未通过：realLatencyMs = nil、realSpeedMBps = 0.0，probeMode = target.failedProbeMode
    /// - 未入选的候选：原样保留（Stage-1 CF 直连指标）
    /// - **整批全部未通过**：全部标记 probeMode = "fallback"，清空实测指标，彻底回退到 Stage-1 CF 直连结果
    static func applyOutcomes(
        _ results: [SpeedTestResult],
        outcomes: [String: RealProbeOutcome],
        candidates: [String],
        target: ProbeTarget = .google
    ) -> [SpeedTestResult] {
        if candidates.isEmpty { return results }
        let candidateSet = Set(candidates)
        let anyPassed = candidates.contains { ip in outcomes[ip]?.passed == true }
        if !anyPassed {
            return results.map { r in
                var copy = r
                copy.realLatencyMs = nil
                copy.realSpeedMBps = nil
                copy.probeMode = SpeedTestResult.probeModeFallback
                return copy
            }
        }
        return results.map { r in
            if !candidateSet.contains(r.ipAddress) { return r }
            var copy = r
            if let outcome = outcomes[r.ipAddress], outcome.passed {
                copy.realLatencyMs = outcome.latencyMs
                copy.realSpeedMBps = (outcome.speedMBps.isFinite && outcome.speedMBps > 0) ? outcome.speedMBps : 0.0
                copy.probeMode = target.probeMode
            } else {
                copy.realLatencyMs = nil
                copy.realSpeedMBps = 0.0
                copy.probeMode = target.failedProbeMode
            }
            return copy
        }
    }
}

/// Stage-2 真·实测执行器抽象：为候选提供本地 HTTP/SOCKS 入口端口。
/// - 隧道已连接时：`TunnelProbePortServer` 用 CommandServer 热重载「主配置 + 探测 mixed 入站」；
/// - 未连接（App 进程内）：`EphemeralProbePortServer` 用 App 进程内 Libbox 临时服务提供入口。
protocol ProbePortServer: AnyObject {
    /// 为候选准备本地探测入口（端口由 Optimizer 分配好、与 candidates 一一对应）；返回是否成功
    func start(candidates: [String], ports: [Int]) -> Bool
    func stop()
}
