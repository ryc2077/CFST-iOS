import Foundation

/// Stage-2 真·实测引擎：通过本地 HTTP 代理端口（127.0.0.1:<port> → sing-box mixed 入站 → 候选 CF IP → Worker → 目标源站）
/// 测量目标延迟与下载速度。
///
/// 与 Android 版 RealGoogleProbe 语义一致：
/// - 延迟：「1 次预热 + 1 次计时」——第 1 次建立 WS+TLS 隧道（不计入），第 2 次复用同一 URLSession 连接计时；
///   第 1 次拿不到可接受的响应码 → 该候选未通过（fail-fast）；第 2 次失败则退回第 1 次耗时。
/// - 下载：`Range: bytes=0-10485759`（10MB 上限，4 秒封顶，2.5 秒零字节看门狗），接受 200 / 206。
final class ProbeEngine {

    struct Candidate {
        let ip: String
        let port: Int
    }

    private let isCancelled: () -> Bool

    init(isCancelled: @escaping () -> Bool) {
        self.isCancelled = isCancelled
    }

    /// 并发（有界 3）测量所有候选；onProgress(done, total, ip)；completion 在所有候选结束后回调（主队列之外的内部队列）
    func run(
        candidates: [Candidate],
        target: ProbeTarget,
        onProgress: @escaping (Int, Int, String) -> Void,
        completion: @escaping ([String: RealProbeOutcome]) -> Void
    ) {
        if candidates.isEmpty {
            completion([:])
            return
        }
        let total = candidates.count
        let lock = NSLock()
        var outcomes: [String: RealProbeOutcome] = [:]
        var doneCount = 0
        let pump = ConcurrencyPump<Candidate>(
            items: candidates,
            limit: RealProbeSpec.concurrency,
            isStopped: { [weak self] in self?.isCancelled() ?? true },
            schedule: { block in
                DispatchQueue.global(qos: .utility).async(execute: block)
            },
            work: { [weak self] candidate, done in
                guard let self = self else { done(); return }
                if self.isCancelled() {
                    done()
                    return
                }
                self.measure(proxyPort: candidate.port, target: target) { outcome in
                    lock.lock()
                    outcomes[candidate.ip] = outcome
                    doneCount += 1
                    let current = doneCount
                    lock.unlock()
                    onProgress(current, total, candidate.ip)
                    done()
                }
            },
            completionQueue: DispatchQueue.global(qos: .utility),
            completion: {
                lock.lock()
                let snapshot = outcomes
                lock.unlock()
                completion(snapshot)
            }
        )
        pump.start()
    }

    /// 测一个候选：先测目标延迟，通过后再测下载速度
    func measure(proxyPort: Int, target: ProbeTarget, completion: @escaping (RealProbeOutcome) -> Void) {
        if isCancelled() {
            completion(.failed)
            return
        }
        measureLatency(proxyPort: proxyPort, target: target) { latency in
            guard let latency = latency else {
                completion(.failed)
                return
            }
            if self.isCancelled() {
                completion(.failed)
                return
            }
            self.measureDownload(proxyPort: proxyPort, target: target) { speed in
                completion(RealProbeOutcome(latencyMs: latency, speedMBps: speed))
            }
        }
    }

    // MARK: - 本地代理 URLSession

    private func makeSession(proxyPort: Int, timeoutMs: Int) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [
            "HTTPEnable": 1,
            "HTTPProxy": "127.0.0.1",
            "HTTPPort": proxyPort,
            "HTTPSEnable": 1,
            "HTTPSProxy": "127.0.0.1",
            "HTTPSPort": proxyPort,
            "ProxyAutoConfigEnable": 0
        ]
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = Double(timeoutMs) / 1000.0
        config.timeoutIntervalForResource = Double(timeoutMs) / 1000.0
        config.httpMaximumConnectionsPerHost = 1
        return URLSession(configuration: config)
    }

    /// 发一次目标延迟探测请求：拿到目标接受的真实源站响应码返回耗时 (ms)，否则返回 nil
    private func onceLatency(session: URLSession, target: ProbeTarget, completion: @escaping (Double?) -> Void) {
        guard let url = URL(string: target.latencyUrl) else {
            completion(nil)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = Double(RealProbeSpec.latencyTimeoutMs) / 1000.0
        request.setValue(RealProbeSpec.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        let started = DispatchTime.now().uptimeNanoseconds
        let lock = NSLock()
        var finished = false

        let task = session.dataTask(with: request) { data, response, error in
            lock.lock()
            let first = !finished
            if first { finished = true }
            lock.unlock()
            guard first else { return }
            if error != nil {
                completion(nil)
                return
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            if !target.isAcceptedLatencyCode(code) {
                completion(nil)
                return
            }
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds &- started) / 1_000_000.0
            completion((elapsed.isFinite && elapsed > 0) ? elapsed : nil)
            _ = data
        }
        let timeoutWork = DispatchWorkItem {
            lock.lock()
            let fire = !finished
            if fire { finished = true }
            lock.unlock()
            if fire {
                task.cancel()
                completion(nil)
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(
            deadline: .now() + .milliseconds(RealProbeSpec.latencyTimeoutMs + 300),
            execute: timeoutWork
        )
        task.resume()
    }

    /// 「1 次预热 + 1 次计时」（同一 session 复用冷启动建立的隧道连接）
    private func measureLatency(proxyPort: Int, target: ProbeTarget, completion: @escaping (Double?) -> Void) {
        let session = makeSession(proxyPort: proxyPort, timeoutMs: RealProbeSpec.latencyTimeoutMs)
        onceLatency(session: session, target: target) { [weak self] warm in
            guard let self = self, warm != nil else {
                session.invalidateAndCancel()
                completion(nil)
                return
            }
            if self.isCancelled() {
                session.invalidateAndCancel()
                completion(nil)
                return
            }
            self.onceLatency(session: session, target: target) { timed in
                session.finishTasksAndInvalidate()
                let value = timed ?? warm
                if let value = value {
                    completion(SpeedTestResult.round2(value))
                } else {
                    completion(nil)
                }
            }
        }
    }

    /// 经本地代理下载目标资产（Range 10MB，4 秒封顶，2.5 秒零字节看门狗）
    private func measureDownload(proxyPort: Int, target: ProbeTarget, completion: @escaping (Double) -> Void) {
        let probe = DownloadProbe(
            proxyPort: proxyPort,
            url: target.downloadUrl,
            rangeHeader: target.downloadRangeHeader,
            acceptedCodes: target.downloadAcceptedCodes,
            maxBytes: target.downloadMaxBytes,
            capMs: RealProbeSpec.downloadCapMs,
            zeroByteTimeoutMs: RealProbeSpec.zeroByteTimeoutMs,
            timeoutMs: RealProbeSpec.latencyTimeoutMs,
            isCancelled: isCancelled,
            completion: completion
        )
        probe.start()
    }
}

/// 基于 URLSessionDataDelegate 的下载吞吐探测（只统计 body 字节，实时计数）。
private final class DownloadProbe: NSObject, URLSessionDataDelegate {
    private let proxyPort: Int
    private let url: URL
    private let rangeHeader: String
    private let acceptedCodes: Set<Int>
    private let maxBytes: Int64
    private let capMs: Int
    private let zeroByteTimeoutMs: Int
    private let isCancelled: () -> Bool
    private let completion: (Double) -> Void

    private var session: URLSession?
    private var task: URLSessionDataTask?
    private let lock = NSLock()
    private var bytes: Int64 = 0
    private var finished = false
    private var zeroByteAbort = false
    private var statusAccepted = true
    private var startedNs: UInt64 = 0

    init(
        proxyPort: Int,
        url: String,
        rangeHeader: String,
        acceptedCodes: Set<Int>,
        maxBytes: Int64,
        capMs: Int,
        zeroByteTimeoutMs: Int,
        timeoutMs: Int,
        isCancelled: @escaping () -> Bool,
        completion: @escaping (Double) -> Void
    ) {
        self.proxyPort = proxyPort
        self.url = URL(string: url) ?? URL(string: "https://dl.google.com/")!
        self.rangeHeader = rangeHeader
        self.acceptedCodes = acceptedCodes
        self.maxBytes = maxBytes
        self.capMs = capMs
        self.zeroByteTimeoutMs = zeroByteTimeoutMs
        self.isCancelled = isCancelled
        self.completion = completion
        super.init()
    }

    func start() {
        if isCancelled() {
            finish()
            return
        }
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [
            "HTTPEnable": 1,
            "HTTPProxy": "127.0.0.1",
            "HTTPPort": proxyPort,
            "HTTPSEnable": 1,
            "HTTPSProxy": "127.0.0.1",
            "HTTPSPort": proxyPort,
            "ProxyAutoConfigEnable": 0
        ]
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpMaximumConnectionsPerHost = 1
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 12

        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.session = session

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(RealProbeSpec.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue(rangeHeader, forHTTPHeaderField: "Range")

        startedNs = DispatchTime.now().uptimeNanoseconds
        let task = session.dataTask(with: request)
        self.task = task
        task.resume()

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(capMs)) { [weak self] in
            self?.finish()
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(zeroByteTimeoutMs)) { [weak self] in
            guard let self = self else { return }
            self.lock.lock()
            let noBytes = self.bytes == 0 && !self.finished
            if noBytes { self.zeroByteAbort = true }
            self.lock.unlock()
            if noBytes { self.finish() }
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        let ok = acceptedCodes.contains(code)
        lock.lock()
        statusAccepted = ok
        lock.unlock()
        completionHandler(ok ? .allow : .cancel)
        if !ok { finish() }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        bytes += Int64(data.count)
        let reachedMax = bytes >= maxBytes
        let cancelled = isCancelled()
        lock.unlock()
        if reachedMax || cancelled {
            finish()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish()
    }

    private func finish() {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let totalBytes = bytes
        let aborted = zeroByteAbort
        let statusOk = statusAccepted
        lock.unlock()

        task?.cancel()
        session?.invalidateAndCancel()
        task = nil
        session = nil

        let elapsedNs = DispatchTime.now().uptimeNanoseconds &- startedNs
        let elapsedMs = Double(elapsedNs) / 1_000_000.0
        var speed = 0.0
        if statusOk && totalBytes > 0 && !aborted && !isCancelled() && elapsedMs > 0 {
            let speedBps = Double(totalBytes) * 1000.0 / elapsedMs
            speed = (speedBps / (1024.0 * 1024.0) * 100).rounded() / 100
        }
        completion(speed)
    }
}
