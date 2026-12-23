import Foundation

/// 无阻塞并发泵：按 `limit` 限制同时在执行的任务数，完全由回调驱动。
/// 内部不阻塞任何线程（不使用 DispatchSemaphore.wait），因此不会耗尽 GCD 线程池。
private final class ConcurrencyPump<T> {
    private let lock = NSLock()
    private let items: [T]
    private let limit: Int
    private let isStopped: () -> Bool
    private let schedule: (@escaping () -> Void) -> Void
    private let work: (T, @escaping () -> Void) -> Void
    private let completionQueue: DispatchQueue
    private let completion: () -> Void

    private var nextIndex = 0
    private var active = 0
    private var didComplete = false

    init(
        items: [T],
        limit: Int,
        isStopped: @escaping () -> Bool,
        schedule: @escaping (@escaping () -> Void) -> Void,
        work: @escaping (T, @escaping () -> Void) -> Void,
        completionQueue: DispatchQueue,
        completion: @escaping () -> Void
    ) {
        self.items = items
        self.limit = max(1, limit)
        self.isStopped = isStopped
        self.schedule = schedule
        self.work = work
        self.completionQueue = completionQueue
        self.completion = completion
    }

    func start() {
        pump()
    }

    /// 在锁内收集可以启动的任务（最多补足到 limit），锁外再异步分发；
    /// 没有任何线程会等待。停止后不再启动新任务，等活跃任务回调后结束。
    private func pump() {
        var toStart: [T] = []
        var shouldComplete = false

        lock.lock()
        if didComplete {
            lock.unlock()
            return
        }
        if isStopped() {
            nextIndex = items.count
        }
        while active < limit && nextIndex < items.count {
            toStart.append(items[nextIndex])
            nextIndex += 1
            active += 1
        }
        if active == 0 && nextIndex >= items.count {
            didComplete = true
            shouldComplete = true
        }
        lock.unlock()

        for item in toStart {
            schedule { [weak self] in
                self?.runItem(item)
            }
        }

        if shouldComplete {
            completionQueue.async { [weak self] in
                self?.completion()
            }
        }
    }

    private func runItem(_ item: T) {
        if isStopped() {
            handleDone()
            return
        }

        // 每个任务的 done 只生效一次，防止重复回调导致计数错乱
        let doneLock = NSLock()
        var didCallDone = false
        let done: () -> Void = { [weak self] in
            doneLock.lock()
            let first = !didCallDone
            if first { didCallDone = true }
            doneLock.unlock()
            guard first else { return }
            self?.handleDone()
        }

        work(item, done)
    }

    private func handleDone() {
        lock.lock()
        if active > 0 { active -= 1 }
        lock.unlock()
        pump()
    }
}

/// 测速核心引擎（iOS 12.0+ 纯回调 + GCD 实现，无 Swift Concurrency 依赖）
final class SpeedTestEngine {
    struct TestConfig {
        var testCount: Int = 100
        var pingCount: Int = 3
        var pingTimeout: Int = 1000
        var enableDownloadTest: Bool = true
        var downloadDurationMs: Int = 10000
        var speedLimit: Double = 0.0
        var latencyLimit: Double = 0.0
        var port: Int = 443
        var downloadTestCount: Int = 20
        var maxConcurrentDownloads: Int = 5
        var maxConcurrentPings: Int = 8
        var enableTargetProbe: Bool = false
        var targetDomain: String = ""
        var targetWsPath: String = ""
        /// 空字符串 = 不限国家；如 "HK" / "SG" / "JP" / "US" = 仅保留该国家/地区机房
        var targetCountryCode: String = ""
    }

    struct TestProgress {
        let current: Int
        let total: Int
        let currentIp: String
        let status: String
    }

    // MARK: - Internal helpers

    private final class Counter {
        private let lock = NSLock()
        private var value = 0
        func increment() -> Int {
            lock.lock()
            value += 1
            let v = value
            lock.unlock()
            return v
        }
    }

    private final class RunContext {
        let lock = NSLock()
        var results: [SpeedTestResult] = []
        var coloCache: [String: String] = [:]
        var finished = false
    }

    private final class ColoBox {
        let lock = NSLock()
        var colo: String = ""
        func set(_ value: String) {
            lock.lock(); colo = value; lock.unlock()
        }
        func get() -> String {
            lock.lock(); defer { lock.unlock() }
            return colo
        }
    }

    private final class SpeedBox {
        let lock = NSLock()
        var speed: Double = 0.0
        func set(_ value: Double) {
            lock.lock(); speed = value; lock.unlock()
        }
        func get() -> Double {
            lock.lock(); defer { lock.unlock() }
            return speed
        }
    }

    // MARK: - State

    private let stateLock = NSLock()
    private var shouldStopFlag = false
    private var runningFlag = false
    /// 当前阶段的并发泵（强引用保活，阶段完成时清空）
    private var currentPump: AnyObject?

    private let callbackQueue = DispatchQueue(label: "com.cfst.ios.engine.callbacks")
    private let coordinatorQueue = DispatchQueue(label: "com.cfst.ios.engine.coordinator")
    private let batchQueue = DispatchQueue(label: "com.cfst.ios.engine.batch", attributes: .concurrent)

    var isRunning: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return runningFlag
    }

    func stop() {
        stateLock.lock()
        shouldStopFlag = true
        stateLock.unlock()
    }

    private func isStopped() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return shouldStopFlag
    }

    private func deliver(_ block: @escaping () -> Void) {
        callbackQueue.async(execute: block)
    }

    // MARK: - Public API

    func startTest(
        ipRanges: [IpRangeParser.IpRange],
        config: TestConfig,
        onProgress: @escaping (TestProgress) -> Void,
        onResult: @escaping (SpeedTestResult) -> Void,
        onComplete: @escaping ([SpeedTestResult], String?) -> Void
    ) {
        stateLock.lock()
        if runningFlag {
            stateLock.unlock()
            return
        }
        runningFlag = true
        shouldStopFlag = false
        stateLock.unlock()

        let ctx = RunContext()

        coordinatorQueue.async { [weak self] in
            guard let self = self else { return }

            // 1. 采样候选 IP
            let candidates = self.collectCandidateIps(ipRanges: ipRanges, targetCount: config.testCount)
            if candidates.isEmpty {
                self.complete(ctx, errorMessage: "没有可用的 IP 段，请检查设置或恢复默认 IP 列表", onComplete: onComplete)
                return
            }

            // 2. 并发 TCP Ping
            self.pingCandidates(
                candidates: candidates,
                config: config,
                onProgress: onProgress
            ) { pingResults in
                if self.isStopped() {
                    self.complete(ctx, errorMessage: nil, onComplete: onComplete)
                    return
                }
                if pingResults.isEmpty {
                    let failCount = min(candidates.count, 50)
                    self.complete(
                        ctx,
                        errorMessage: "网络不可达：连续 \(failCount) 次 Ping 失败，请检查网络或确认是否支持 IPv6",
                        onComplete: onComplete
                    )
                    return
                }

                // 3. 目标域名 / WebSocket 专属通道穿透校验（可选）
                self.runTargetProbeIfNeeded(
                    pingResults: pingResults,
                    config: config,
                    ctx: ctx,
                    onProgress: onProgress
                ) { qualified in
                    if self.isStopped() {
                        self.complete(ctx, errorMessage: nil, onComplete: onComplete)
                        return
                    }

                    // 4. 按国家/地区预筛选（若选择了特定国家，而非“不限国家”）
                    let targetCountry = config.targetCountryCode
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .uppercased()
                    if !targetCountry.isEmpty {
                        let flag = ColoCountryMapper.flagEmoji(for: targetCountry)
                        let name = ColoCountryMapper.countryName(for: targetCountry)
                        self.emitProgress(
                            TestProgress(current: 0, total: qualified.count, currentIp: "\(flag) \(name)", status: "正在筛选 \(flag) \(name) 机房..."),
                            onProgress: onProgress
                        )

                        self.filterByCountry(
                            items: qualified,
                            targetCountry: targetCountry,
                            concurrency: config.maxConcurrentPings,
                            onProgress: onProgress
                        ) { filtered in
                            if self.isStopped() {
                                self.complete(ctx, errorMessage: nil, onComplete: onComplete)
                                return
                            }
                            ctx.lock.lock()
                            for entry in filtered {
                                ctx.coloCache[entry.0] = entry.2
                            }
                            ctx.lock.unlock()

                            let filteredPairs: [(String, TcpPingTest.PingResult)] = filtered.map { ($0.0, $0.1) }
                            if filteredPairs.isEmpty {
                                self.complete(
                                    ctx,
                                    errorMessage: "未筛出 \(flag) \(name) 机房节点，可尝试增大测试数量、切换指定网段或改选「🌐 不限国家」",
                                    onComplete: onComplete
                                )
                                return
                            }

                            self.continueAfterCountryFilter(
                                qualified: filteredPairs,
                                config: config,
                                ctx: ctx,
                                onProgress: onProgress,
                                onResult: onResult,
                                onComplete: onComplete
                            )
                        }
                    } else {
                        self.continueAfterCountryFilter(
                            qualified: qualified,
                            config: config,
                            ctx: ctx,
                            onProgress: onProgress,
                            onResult: onResult,
                            onComplete: onComplete
                        )
                    }
                }
            }
        }
    }

    // MARK: - Stages

    private func runTargetProbeIfNeeded(
        pingResults: [(String, TcpPingTest.PingResult)],
        config: TestConfig,
        ctx: RunContext,
        onProgress: @escaping (TestProgress) -> Void,
        completion: @escaping ([(String, TcpPingTest.PingResult)]) -> Void
    ) {
        let cleanedDomain = DomainProber.cleanDomain(config.targetDomain)
        if config.enableTargetProbe && !cleanedDomain.isEmpty {
            let isWs = !config.targetWsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let label = isWs ? "专属通道穿透校验" : "自定义域名连通性校验"
            emitProgress(
                TestProgress(current: 0, total: pingResults.count, currentIp: cleanedDomain, status: "正在执行 \(label)..."),
                onProgress: onProgress
            )

            probeCandidates(
                items: pingResults,
                domain: cleanedDomain,
                wsPath: config.targetWsPath,
                port: config.port,
                concurrency: config.maxConcurrentPings,
                label: label,
                onProgress: onProgress,
                completion: completion
            )
        } else {
            completion(pingResults)
        }
    }

    private func continueAfterCountryFilter(
        qualified: [(String, TcpPingTest.PingResult)],
        config: TestConfig,
        ctx: RunContext,
        onProgress: @escaping (TestProgress) -> Void,
        onResult: @escaping (SpeedTestResult) -> Void,
        onComplete: @escaping ([SpeedTestResult], String?) -> Void
    ) {
        // 5. 仅延迟模式（关闭下载测速）
        if !config.enableDownloadTest {
            let total = qualified.count
            let counter = Counter()

            runConcurrently(items: qualified, limit: max(1, config.maxConcurrentPings), work: { pair, done in
                if self.isStopped() { done(); return }
                let ip = pair.0
                let pingResult = pair.1

                self.fetchColo(ip: ip, ctx: ctx) { colo in
                    if self.isStopped() { done(); return }
                    let step = counter.increment()
                    self.emitProgress(
                        TestProgress(current: step, total: total, currentIp: ip, status: "正在识别机房地区 (\(step)/\(total))..."),
                        onProgress: onProgress
                    )

                    let result = SpeedTestResult(
                        ipAddress: ip,
                        packetsSent: pingResult.sent,
                        packetsReceived: pingResult.received,
                        packetLoss: pingResult.packetLoss,
                        avgLatency: pingResult.avgLatency,
                        downloadSpeed: 0.0,
                        regionCode: colo
                    )
                    self.addResult(result, to: ctx, onResult: onResult)
                    done()
                }
            }, completion: {
                self.complete(ctx, errorMessage: nil, onComplete: onComplete)
            })
            return
        }

        // 6. 按延迟排序并选取前 downloadTestCount 个执行下载测速
        let sortedByLatency = qualified.sorted { $0.1.avgLatency < $1.1.avgLatency }
        let downloadList = Array(sortedByLatency.prefix(max(1, config.downloadTestCount)))
        let totalDownloads = downloadList.count
        let dlCounter = Counter()

        if let first = downloadList.first {
            emitProgress(
                TestProgress(current: 0, total: totalDownloads, currentIp: first.0, status: "正在下载测速 (0/\(totalDownloads))..."),
                onProgress: onProgress
            )
        }

        runConcurrently(items: downloadList, limit: max(1, config.maxConcurrentDownloads), work: { pair, done in
            if self.isStopped() { done(); return }
            let ip = pair.0
            let pingResult = pair.1

            let joinLock = NSLock()
            var remaining = 2
            let coloBox = ColoBox()
            let speedBox = SpeedBox()

            func join() {
                joinLock.lock()
                remaining -= 1
                let allDone = remaining == 0
                joinLock.unlock()
                guard allDone else { return }
                if self.isStopped() { done(); return }

                let step = dlCounter.increment()
                self.emitProgress(
                    TestProgress(current: step, total: totalDownloads, currentIp: ip, status: "正在下载测速 (\(step)/\(totalDownloads))..."),
                    onProgress: onProgress
                )

                let speed = speedBox.get()
                if config.speedLimit > 0 && speed < config.speedLimit {
                    done()
                    return
                }

                let result = SpeedTestResult(
                    ipAddress: ip,
                    packetsSent: pingResult.sent,
                    packetsReceived: pingResult.received,
                    packetLoss: pingResult.packetLoss,
                    avgLatency: pingResult.avgLatency,
                    downloadSpeed: speed,
                    regionCode: coloBox.get()
                )
                self.addResult(result, to: ctx, onResult: onResult)
                done()
            }

            self.fetchColo(ip: ip, ctx: ctx) { colo in
                coloBox.set(colo)
                join()
            }

            DownloadTest.testDownloadSpeed(
                ip: ip,
                testDurationMs: config.downloadDurationMs,
                isCancelled: { self.isStopped() }
            ) { speed in
                speedBox.set(speed)
                join()
            }
        }, completion: {
            self.complete(ctx, errorMessage: nil, onComplete: onComplete)
        })
    }

    // MARK: - Batch helpers

    /// 以受限并发数执行一组异步任务，每个任务完成后调用 done()，全部结束后在 coordinatorQueue 回调 completion。
    /// 使用纯回调的 ConcurrencyPump（无 DispatchSemaphore、无线程阻塞），
    /// 任何时刻最多只有 limit 个任务在途，不会耗尽 GCD 线程池。
    private func runConcurrently<T>(
        items: [T],
        limit: Int,
        work: @escaping (T, @escaping () -> Void) -> Void,
        completion: @escaping () -> Void
    ) {
        guard !items.isEmpty else {
            completion()
            return
        }

        let pump = ConcurrencyPump<T>(
            items: items,
            limit: limit,
            isStopped: { [weak self] in self?.isStopped() ?? true },
            schedule: { [weak self] block in
                self?.batchQueue.async(execute: block)
            },
            work: work,
            completionQueue: coordinatorQueue,
            completion: { [weak self] in
                if let self = self {
                    self.stateLock.lock()
                    self.currentPump = nil
                    self.stateLock.unlock()
                }
                completion()
            }
        )

        stateLock.lock()
        currentPump = pump
        stateLock.unlock()

        pump.start()
    }

    private func fetchColo(ip: String, ctx: RunContext, completion: @escaping (String) -> Void) {
        ctx.lock.lock()
        let cached = ctx.coloCache[ip]
        ctx.lock.unlock()
        if let cached = cached, !cached.isEmpty {
            completion(cached)
            return
        }
        CloudflareTrace.getRegionCode(ip: ip) { colo in
            ctx.lock.lock()
            ctx.coloCache[ip] = colo
            ctx.lock.unlock()
            completion(colo)
        }
    }

    private func emitProgress(_ progress: TestProgress, onProgress: @escaping (TestProgress) -> Void) {
        deliver { onProgress(progress) }
    }

    private func addResult(_ result: SpeedTestResult, to ctx: RunContext, onResult: @escaping (SpeedTestResult) -> Void) {
        ctx.lock.lock()
        ctx.results.append(result)
        ctx.lock.unlock()
        deliver { onResult(result) }
    }

    private func complete(_ ctx: RunContext, errorMessage: String?, onComplete: @escaping ([SpeedTestResult], String?) -> Void) {
        ctx.lock.lock()
        if ctx.finished {
            ctx.lock.unlock()
            return
        }
        ctx.finished = true
        let results = ctx.results
        ctx.lock.unlock()

        stateLock.lock()
        runningFlag = false
        stateLock.unlock()

        let sorted = results.sorted()
        deliver {
            onComplete(sorted, errorMessage)
        }
    }

    private func collectCandidateIps(ipRanges: [IpRangeParser.IpRange], targetCount: Int) -> [String] {
        let v4Ranges = ipRanges.filter { !$0.isIpv6 }
        let v6Ranges = ipRanges.filter { $0.isIpv6 }

        var result: [String] = []
        var seen = Set<String>()

        if !v4Ranges.isEmpty && !v6Ranges.isEmpty {
            // 双栈模式：IPv4 与 IPv6 各采样一半，避免任一侧被网段数量淹没
            let v4Target = max(1, targetCount / 2)
            appendSamples(from: v4Ranges, targetCount: v4Target, result: &result, seen: &seen)
            let v6Target = max(1, targetCount - result.count)
            appendSamples(from: v6Ranges, targetCount: v6Target, result: &result, seen: &seen)
        } else if !v6Ranges.isEmpty {
            appendSamples(from: v6Ranges, targetCount: targetCount, result: &result, seen: &seen)
        } else {
            appendSamples(from: v4Ranges, targetCount: targetCount, result: &result, seen: &seen)
        }

        return result
    }

    private func appendSamples(
        from ranges: [IpRangeParser.IpRange],
        targetCount: Int,
        result: inout [String],
        seen: inout Set<String>
    ) {
        guard !ranges.isEmpty, targetCount > 0 else { return }
        var added = 0
        var attempts = 0
        let maxAttempts = max(targetCount * 20, 100)

        while added < targetCount && !isStopped() && attempts < maxAttempts {
            guard let ip = IpRangeParser.getRandomIp(from: ranges) else {
                attempts += 1
                continue
            }
            if seen.insert(ip).inserted {
                result.append(ip)
                added += 1
            } else {
                attempts += 1
            }
        }
    }

    private func pingCandidates(
        candidates: [String],
        config: TestConfig,
        onProgress: @escaping (TestProgress) -> Void,
        completion: @escaping ([(String, TcpPingTest.PingResult)]) -> Void
    ) {
        let total = candidates.count
        let counter = Counter()
        let collectLock = NSLock()
        var passed: [(String, TcpPingTest.PingResult)] = []

        runConcurrently(items: candidates, limit: max(1, config.maxConcurrentPings), work: { ip, done in
            let step = counter.increment()
            self.emitProgress(
                TestProgress(current: step, total: total, currentIp: ip, status: "正在 Ping 测试 (\(step)/\(total))..."),
                onProgress: onProgress
            )

            TcpPingTest.ping(
                ip: ip,
                port: config.port,
                count: config.pingCount,
                timeoutMs: config.pingTimeout,
                isCancelled: { self.isStopped() }
            ) { pingResult in
                if pingResult.received > 0 &&
                    !(config.latencyLimit > 0 && pingResult.avgLatency > config.latencyLimit) {
                    collectLock.lock()
                    passed.append((ip, pingResult))
                    collectLock.unlock()
                }
                done()
            }
        }, completion: {
            completion(passed)
        })
    }

    private func probeCandidates(
        items: [(String, TcpPingTest.PingResult)],
        domain: String,
        wsPath: String,
        port: Int,
        concurrency: Int,
        label: String,
        onProgress: @escaping (TestProgress) -> Void,
        completion: @escaping ([(String, TcpPingTest.PingResult)]) -> Void
    ) {
        let total = items.count
        let counter = Counter()
        let isWs = !wsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let collectLock = NSLock()
        var passed: [(String, TcpPingTest.PingResult)] = []

        runConcurrently(items: items, limit: max(1, concurrency), work: { pair, done in
            let ip = pair.0
            let finishProbe: (Bool) -> Void = { ok in
                let step = counter.increment()
                self.emitProgress(
                    TestProgress(current: step, total: total, currentIp: ip, status: "正在执行 \(label) (\(step)/\(total))..."),
                    onProgress: onProgress
                )
                if ok {
                    collectLock.lock()
                    passed.append(pair)
                    collectLock.unlock()
                }
                done()
            }

            if isWs {
                DomainProber.probeWebSocket(ip: ip, rawDomain: domain, rawPath: wsPath, port: port, completion: finishProbe)
            } else {
                DomainProber.probeDomain(ip: ip, rawDomain: domain, port: port, completion: finishProbe)
            }
        }, completion: {
            completion(passed)
        })
    }

    private func filterByCountry(
        items: [(String, TcpPingTest.PingResult)],
        targetCountry: String,
        concurrency: Int,
        onProgress: @escaping (TestProgress) -> Void,
        completion: @escaping ([(String, TcpPingTest.PingResult, String)]) -> Void
    ) {
        let total = items.count
        let counter = Counter()
        let flag = ColoCountryMapper.flagEmoji(for: targetCountry)
        let name = ColoCountryMapper.countryName(for: targetCountry)
        let collectLock = NSLock()
        var matched: [(String, TcpPingTest.PingResult, String)] = []

        runConcurrently(items: items, limit: max(1, concurrency), work: { pair, done in
            CloudflareTrace.getRegionCode(ip: pair.0) { colo in
                let step = counter.increment()
                self.emitProgress(
                    TestProgress(current: step, total: total, currentIp: pair.0, status: "正在筛选 \(flag) \(name) (\(step)/\(total))..."),
                    onProgress: onProgress
                )
                if ColoCountryMapper.matches(colo: colo, targetCountryCode: targetCountry) {
                    collectLock.lock()
                    matched.append((pair.0, pair.1, colo))
                    collectLock.unlock()
                }
                done()
            }
        }, completion: {
            completion(matched)
        })
    }
}
