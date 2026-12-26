import Foundation

/// 一次优选的结果
struct OptimizeOutcome {
    var results: [SpeedTestResult] = []
    var error: String? = nil
    var cancelled: Bool = false
}

/// 双阶段优选编排器（App 进程与 Tunnel 扩展进程共用）：
/// Stage-1：SpeedTestEngine（TCP Ping + Colo + CF 下载测速，按 IpRanker 综合分排位）
/// Stage-2：从 Stage-1 结果挑前 8 个候选 → 经临时本地探测入口（mixed inbound → 候选 CF IP → Worker → 目标）
///          测真实目标延迟 + 下载速度 → 合并结果 → 最终 IpRanker.sort。
final class Optimizer {

    private let engine = SpeedTestEngine()
    private let stateLock = NSLock()
    private var cancelledFlag = false
    private var probeServer: ProbePortServer?
    private let probeServerProvider: () -> ProbePortServer?

    init(probeServerProvider: @escaping () -> ProbePortServer?) {
        self.probeServerProvider = probeServerProvider
    }

    private var isCancelled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return cancelledFlag
    }

    func cancel() {
        stateLock.lock()
        cancelledFlag = true
        stateLock.unlock()
        engine.stop()
        probeServer?.stop()
    }

    func run(
        config: OptimizeConfig,
        node: CfNewNode,
        onProgress: @escaping (SpeedTestEngine.TestProgress) -> Void,
        onComplete: @escaping (OptimizeOutcome) -> Void
    ) {
        stateLock.lock()
        cancelledFlag = false
        stateLock.unlock()

        let ranges = config.resolveIpRanges()
        if ranges.isEmpty {
            onComplete(OptimizeOutcome(results: [], error: "没有可用的 IP 段，请检查设置或恢复默认 IP 列表", cancelled: false))
            return
        }

        let engineConfig = config.engineConfig()
        engine.startTest(
            ipRanges: ranges,
            config: engineConfig,
            onProgress: { [weak self] progress in
                if self?.isCancelled == false {
                    onProgress(progress)
                }
            },
            onResult: { _ in },
            onComplete: { [weak self] results, error in
                guard let self = self else { return }
                if self.isCancelled {
                    onComplete(OptimizeOutcome(results: [], error: nil, cancelled: true))
                    return
                }
                if let error = error {
                    onComplete(OptimizeOutcome(results: results, error: error, cancelled: false))
                    return
                }
                if results.isEmpty {
                    onComplete(OptimizeOutcome(results: [], error: "本次优选没有找到可用 IP", cancelled: false))
                    return
                }
                // ☁️ Cloudflare 默认（或双阶段实测关闭）：跳过 Stage-2 临时 sing-box 二次探测，
                // 直接按 Stage-1 CF 边缘直连测速结果（速度 > 0 已知机房 > 速度 > 0 N/A > 0 速）排位。
                if config.probeTarget == .cloudflare || !config.realProbeEnabled {
                    onComplete(OptimizeOutcome(results: IpRanker.sort(results), error: nil, cancelled: false))
                    return
                }
                self.runStage2(results: results, config: config, node: node, onProgress: onProgress) { final in
                    if self.isCancelled {
                        onComplete(OptimizeOutcome(results: [], error: nil, cancelled: true))
                    } else {
                        onComplete(OptimizeOutcome(results: final, error: nil, cancelled: false))
                    }
                }
            }
        )
    }

    // MARK: - Stage-2 真·实测

    private func runStage2(
        results: [SpeedTestResult],
        config: OptimizeConfig,
        node: CfNewNode,
        onProgress: @escaping (SpeedTestEngine.TestProgress) -> Void,
        completion: @escaping ([SpeedTestResult]) -> Void
    ) {
        guard config.usesRealProbe else {
            completion(IpRanker.sort(results))
            return
        }
        let top = RealGoogleStage.selectTopCandidates(results, topN: config.realProbeTopN)
        guard !top.isEmpty else {
            completion(results)
            return
        }
        let candidates = top.map { $0.ipAddress }
        let target = config.probeTarget
        let ports = Optimizer.allocateFreePorts(count: candidates.count)

        guard ports.count == candidates.count,
              let server = probeServerProvider(),
              server.start(candidates: candidates, ports: ports) else {
            // 探测服务不可用 → 诚实标注整批回退（绝不把 CF 直连结果冒充成实测）
            let updated = RealGoogleStage.applyOutcomes(results, outcomes: [:], candidates: candidates, target: target)
            completion(IpRanker.sort(updated))
            return
        }
        probeServer = server

        onProgress(SpeedTestEngine.TestProgress(
            current: 0,
            total: candidates.count,
            currentIp: candidates.first ?? "",
            status: target.progressText(done: 0, total: candidates.count)
        ))

        let items = zip(candidates, ports).map { ProbeEngine.Candidate(ip: $0.0, port: $0.1) }
        let probeEngine = ProbeEngine(isCancelled: { [weak self] in self?.isCancelled ?? true })
        probeEngine.run(
            candidates: items,
            target: target,
            onProgress: { [weak self] done, total, ip in
                if self?.isCancelled == false {
                    onProgress(SpeedTestEngine.TestProgress(
                        current: done,
                        total: total,
                        currentIp: ip,
                        status: target.progressText(done: done, total: total)
                    ))
                }
            },
            completion: { [weak self] outcomes in
                self?.probeServer?.stop()
                self?.probeServer = nil
                let updated = RealGoogleStage.applyOutcomes(results, outcomes: outcomes, candidates: candidates, target: target)
                completion(IpRanker.sort(updated))
            }
        )
    }

    // MARK: - 本地探测端口分配

    /// 在 21000–29000 范围内寻找空闲的 127.0.0.1 TCP 端口
    static func allocateFreePorts(count: Int) -> [Int] {
        guard count > 0 else { return [] }
        var ports: [Int] = []
        var attempts = 0
        var candidate = 21000 + Int.random(in: 0..<60)
        while ports.count < count && attempts < count * 80 {
            attempts += 1
            let p = candidate
            candidate += 1
            if candidate > 29000 { candidate = 21000 }
            if isPortFree(p) {
                ports.append(p)
            }
        }
        return ports
    }

    private static func isPortFree(_ port: Int) -> Bool {
        #if canImport(Glibc)
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        if fd < 0 { return false }
        defer { close(fd) }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var addr = addr4(port)
        return withUnsafeMutablePointer(to: &addr) { ptr -> Bool in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }

    private static func addr4(_ port: Int) -> sockaddr_in {
        var addr = sockaddr_in()
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port)).bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        return addr
    }
}
