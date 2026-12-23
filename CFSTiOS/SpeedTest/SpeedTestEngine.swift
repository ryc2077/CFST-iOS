import Foundation

/// 并发信号量（Swift Concurrency 专用，避免阻塞线程池）
actor AsyncSemaphore {
    private var value: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(value: Int) {
        self.value = max(1, value)
    }

    func wait() async {
        if value > 0 {
            value -= 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func signal() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            value += 1
        }
    }
}

/// 测速核心引擎
actor SpeedTestEngine {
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

    private var shouldStop = false
    private var running = false

    func stop() {
        shouldStop = true
    }

    func isRunning() -> Bool {
        running
    }

    func startTest(
        ipRanges: [IpRangeParser.IpRange],
        config: TestConfig,
        onProgress: @escaping @Sendable (TestProgress) -> Void,
        onResult: @escaping @Sendable (SpeedTestResult) -> Void,
        onComplete: @escaping @Sendable ([SpeedTestResult], String?) -> Void
    ) async {
        guard !running else { return }
        running = true
        shouldStop = false

        var collectedResults: [SpeedTestResult] = []
        var errorMessage: String? = nil

        defer {
            running = false
            let sorted = collectedResults.sorted()
            onComplete(sorted, errorMessage)
        }

        // 1. 采样候选 IP
        let candidates = collectCandidateIps(ipRanges: ipRanges, targetCount: config.testCount)
        if candidates.isEmpty {
            errorMessage = "没有可用的 IP 段，请检查设置或恢复默认 IP 列表"
            return
        }

        // 2. 并发 TCP Ping
        let pingResults = await pingCandidates(candidates: candidates, config: config, onProgress: onProgress)
        if shouldStop { return }

        if pingResults.isEmpty {
            let failCount = min(candidates.count, 50)
            errorMessage = "网络不可达：连续 \(failCount) 次 Ping 失败，请检查网络或确认是否支持 IPv6"
            return
        }

        // 3. 目标域名 / WebSocket 专属通道穿透校验（可选）
        var qualified: [(String, TcpPingTest.PingResult)]
        if config.enableTargetProbe && !DomainProber.cleanDomain(config.targetDomain).isEmpty {
            let cleanedDomain = DomainProber.cleanDomain(config.targetDomain)
            let isWs = !config.targetWsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let label = isWs ? "专属通道穿透校验" : "自定义域名连通性校验"

            onProgress(TestProgress(current: 0, total: pingResults.count, currentIp: cleanedDomain, status: "正在执行 \(label)..."))

            qualified = await probeCandidates(
                items: pingResults,
                domain: cleanedDomain,
                wsPath: config.targetWsPath,
                port: config.port,
                concurrency: config.maxConcurrentPings,
                label: label,
                onProgress: onProgress
            )
            if shouldStop { return }
        } else {
            qualified = pingResults
        }

        // 4. 按国家/地区预筛选（若选择了特定国家，而非“不限国家”）
        let targetCountry = config.targetCountryCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var coloCache: [String: String] = [:]

        if !targetCountry.isEmpty {
            let flag = ColoCountryMapper.flagEmoji(for: targetCountry)
            let name = ColoCountryMapper.countryName(for: targetCountry)
            onProgress(TestProgress(current: 0, total: qualified.count, currentIp: "\(flag) \(name)", status: "正在筛选 \(flag) \(name) 机房..."))

            let filtered = await filterByCountry(
                items: qualified,
                targetCountry: targetCountry,
                concurrency: config.maxConcurrentPings,
                onProgress: onProgress
            )
            if shouldStop { return }

            for (ip, _, colo) in filtered {
                coloCache[ip] = colo
            }
            qualified = filtered.map { ($0.0, $0.1) }

            if qualified.isEmpty {
                errorMessage = "未筛出 \(flag) \(name) 机房节点，可尝试增大测试数量、切换指定网段或改选「🌐 不限国家」"
                return
            }
        }

        // 5. 仅延迟模式（关闭下载测速）
        if !config.enableDownloadTest {
            let semaphore = AsyncSemaphore(value: max(1, config.maxConcurrentPings))
            let total = qualified.count
            let counter = ProgressCounter()

            await withTaskGroup(of: SpeedTestResult?.self) { group in
                for (ip, pingResult) in qualified {
                    if shouldStop { break }
                    group.addTask { [coloCache] in
                        await semaphore.wait()
                        defer { Task { await semaphore.signal() } }
                        if await self.isStopped() { return nil }

                        let colo: String
                        if let cached = coloCache[ip] {
                            colo = cached
                        } else {
                            colo = await CloudflareTrace.getRegionCode(ip: ip)
                        }

                        let done = await counter.increment()
                        onProgress(TestProgress(current: done, total: total, currentIp: ip, status: "正在识别机房地区 (\(done)/\(total))..."))

                        return SpeedTestResult(
                            ipAddress: ip,
                            packetsSent: pingResult.sent,
                            packetsReceived: pingResult.received,
                            packetLoss: pingResult.packetLoss,
                            avgLatency: pingResult.avgLatency,
                            downloadSpeed: 0.0,
                            regionCode: colo
                        )
                    }
                }
                for await item in group {
                    if let result = item {
                        collectedResults.append(result)
                        onResult(result)
                    }
                }
            }
            return
        }

        // 6. 按延迟排序并选取前 downloadTestCount 个执行下载测速
        let topCandidates = qualified
            .sorted { $0.1.avgLatency < $1.1.avgLatency }
            .prefix(max(1, config.downloadTestCount))
        let downloadList = Array(topCandidates)
        let totalDownloads = downloadList.count
        let dlSemaphore = AsyncSemaphore(value: max(1, config.maxConcurrentDownloads))
        let dlCounter = ProgressCounter()

        if let first = downloadList.first {
            onProgress(TestProgress(current: 0, total: totalDownloads, currentIp: first.0, status: "正在下载测速 (0/\(totalDownloads))..."))
        }

        await withTaskGroup(of: SpeedTestResult?.self) { group in
            for (ip, pingResult) in downloadList {
                if shouldStop { break }
                let cachedColo = coloCache[ip]
                group.addTask {
                    await dlSemaphore.wait()
                    defer { Task { await dlSemaphore.signal() } }
                    if await self.isStopped() { return nil }

                    async let coloTask: String = {
                        if let cached = cachedColo { return cached }
                        return await CloudflareTrace.getRegionCode(ip: ip)
                    }()

                    let speed = await DownloadTest.testDownloadSpeed(
                        ip: ip,
                        testDurationMs: config.downloadDurationMs
                    )

                    let done = await dlCounter.increment()
                    onProgress(TestProgress(current: done, total: totalDownloads, currentIp: ip, status: "正在下载测速 (\(done)/\(totalDownloads))..."))

                    if config.speedLimit > 0 && speed < config.speedLimit {
                        return nil
                    }

                    let colo = await coloTask
                    return SpeedTestResult(
                        ipAddress: ip,
                        packetsSent: pingResult.sent,
                        packetsReceived: pingResult.received,
                        packetLoss: pingResult.packetLoss,
                        avgLatency: pingResult.avgLatency,
                        downloadSpeed: speed,
                        regionCode: colo
                    )
                }
            }

            for await item in group {
                if let result = item {
                    collectedResults.append(result)
                    onResult(result)
                }
            }
        }
    }

    // MARK: - Helpers

    private func isStopped() -> Bool {
        shouldStop
    }

    private func collectCandidateIps(ipRanges: [IpRangeParser.IpRange], targetCount: Int) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        var attempts = 0
        let maxAttempts = max(targetCount * 20, 100)

        while result.count < targetCount && !shouldStop && attempts < maxAttempts {
            guard let ip = IpRangeParser.getRandomIp(from: ipRanges) else {
                attempts += 1
                continue
            }
            if seen.insert(ip).inserted {
                result.append(ip)
            } else {
                attempts += 1
            }
        }
        return result
    }

    private func pingCandidates(
        candidates: [String],
        config: TestConfig,
        onProgress: @escaping @Sendable (TestProgress) -> Void
    ) async -> [(String, TcpPingTest.PingResult)] {
        let semaphore = AsyncSemaphore(value: max(1, config.maxConcurrentPings))
        let counter = ProgressCounter()
        let total = candidates.count
        var passed: [(String, TcpPingTest.PingResult)] = []

        await withTaskGroup(of: (String, TcpPingTest.PingResult)?.self) { group in
            for ip in candidates {
                if shouldStop { break }
                group.addTask {
                    await semaphore.wait()
                    defer { Task { await semaphore.signal() } }
                    if await self.isStopped() { return nil }

                    let step = await counter.increment()
                    onProgress(TestProgress(current: step, total: total, currentIp: ip, status: "正在 Ping 测试 (\(step)/\(total))..."))

                    let pingResult = await TcpPingTest.ping(
                        ip: ip,
                        port: config.port,
                        count: config.pingCount,
                        timeoutMs: config.pingTimeout
                    )

                    guard pingResult.received > 0 else { return nil }
                    if config.latencyLimit > 0 && pingResult.avgLatency > config.latencyLimit {
                        return nil
                    }
                    return (ip, pingResult)
                }
            }
            for await item in group {
                if let pair = item {
                    passed.append(pair)
                }
            }
        }
        return passed
    }

    private func probeCandidates(
        items: [(String, TcpPingTest.PingResult)],
        domain: String,
        wsPath: String,
        port: Int,
        concurrency: Int,
        label: String,
        onProgress: @escaping @Sendable (TestProgress) -> Void
    ) async -> [(String, TcpPingTest.PingResult)] {
        let semaphore = AsyncSemaphore(value: max(1, concurrency))
        let counter = ProgressCounter()
        let total = items.count
        let isWs = !wsPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var passed: [(String, TcpPingTest.PingResult)] = []

        await withTaskGroup(of: (String, TcpPingTest.PingResult)?.self) { group in
            for pair in items {
                if shouldStop { break }
                group.addTask {
                    await semaphore.wait()
                    defer { Task { await semaphore.signal() } }
                    if await self.isStopped() { return nil }

                    let ok: Bool
                    if isWs {
                        ok = await DomainProber.probeWebSocket(ip: pair.0, rawDomain: domain, rawPath: wsPath, port: port)
                    } else {
                        ok = await DomainProber.probeDomain(ip: pair.0, rawDomain: domain, port: port)
                    }

                    let done = await counter.increment()
                    onProgress(TestProgress(current: done, total: total, currentIp: pair.0, status: "正在执行 \(label) (\(done)/\(total))..."))
                    return ok ? pair : nil
                }
            }
            for await item in group {
                if let pair = item {
                    passed.append(pair)
                }
            }
        }
        return passed
    }

    private func filterByCountry(
        items: [(String, TcpPingTest.PingResult)],
        targetCountry: String,
        concurrency: Int,
        onProgress: @escaping @Sendable (TestProgress) -> Void
    ) async -> [(String, TcpPingTest.PingResult, String)] {
        let semaphore = AsyncSemaphore(value: max(1, concurrency))
        let counter = ProgressCounter()
        let total = items.count
        let flag = ColoCountryMapper.flagEmoji(for: targetCountry)
        let name = ColoCountryMapper.countryName(for: targetCountry)
        var matched: [(String, TcpPingTest.PingResult, String)] = []

        await withTaskGroup(of: (String, TcpPingTest.PingResult, String)?.self) { group in
            for pair in items {
                if shouldStop { break }
                group.addTask {
                    await semaphore.wait()
                    defer { Task { await semaphore.signal() } }
                    if await self.isStopped() { return nil }

                    let colo = await CloudflareTrace.getRegionCode(ip: pair.0)
                    let done = await counter.increment()
                    onProgress(TestProgress(current: done, total: total, currentIp: pair.0, status: "正在筛选 \(flag) \(name) (\(done)/\(total))..."))

                    guard ColoCountryMapper.matches(colo: colo, targetCountryCode: targetCountry) else {
                        return nil
                    }
                    return (pair.0, pair.1, colo)
                }
            }
            for await item in group {
                if let hit = item {
                    matched.append(hit)
                }
            }
        }
        return matched
    }
}

private actor ProgressCounter {
    private var count = 0
    func increment() -> Int {
        count += 1
        return count
    }
}
