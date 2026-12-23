import Foundation
import Network
import os

/// 下载速度测试模块（直连指定 IP + HTTP Host: speed.cloudflare.com + 128KB 缓冲循环拉取）
/// iOS 12.0+ 纯回调实现
enum DownloadTest {
    private static let hostName = "speed.cloudflare.com"
    private static let downloadPath = "/__down?bytes=50000000"
    private static let downloadQueue = DispatchQueue(label: "com.cfst.ios.download", attributes: .concurrent)
    /// 超时计时器独立队列，保证 downloadQueue 繁忙时也能按时完成
    private static let timeoutQueue = DispatchQueue.global(qos: .utility)

    /// 执行下载测速，返回 MB/s
    static func testDownloadSpeed(
        ip: String,
        testDurationMs: Int = 10000,
        isCancelled: @escaping () -> Bool = { false },
        completion: @escaping (Double) -> Void
    ) {
        let startNs = DispatchTime.now().uptimeNanoseconds
        let deadlineNs = startNs &+ UInt64(max(testDurationMs, 1000)) * 1_000_000

        let lock = NSLock()
        var totalBytes: Int64 = 0
        var finished = false

        // 单次生效：无论正常到期、取消、出错还是无流量，completion 只回调一次
        func finish() {
            lock.lock()
            let shouldFinish = !finished
            if shouldFinish { finished = true }
            let bytes = totalBytes
            lock.unlock()
            guard shouldFinish else { return }

            let elapsedNs = DispatchTime.now().uptimeNanoseconds &- startNs
            let elapsedMs = Double(elapsedNs) / 1_000_000.0
            guard elapsedMs > 0, bytes > 0 else {
                completion(0.0)
                return
            }
            let speedBps = (Double(bytes) * 1000.0) / elapsedMs
            let speedMBps = speedBps / (1024.0 * 1024.0)
            completion((speedMBps * 100).rounded() / 100)
        }

        func step() {
            lock.lock()
            let alreadyFinished = finished
            lock.unlock()
            if alreadyFinished { return }

            let now = DispatchTime.now().uptimeNanoseconds
            if now >= deadlineNs || isCancelled() {
                finish()
                return
            }
            let remainingMs = Int((deadlineNs &- now) / 1_000_000)
            if remainingMs <= 100 {
                finish()
                return
            }
            downloadSingleConnection(ip: ip, remainingMs: remainingMs, isCancelled: isCancelled) { bytes, ok in
                lock.lock()
                totalBytes += bytes
                lock.unlock()
                if !ok {
                    finish()
                    return
                }
                step()
            }
        }

        step()
    }

    private static func downloadSingleConnection(
        ip: String,
        remainingMs: Int,
        isCancelled: @escaping () -> Bool,
        completion: @escaping (Int64, Bool) -> Void
    ) {
        guard let port = NWEndpoint.Port(rawValue: 80) else {
            completion(0, false)
            return
        }

        let connection = NWConnection(host: NWEndpoint.Host(ip), port: port, using: .tcp)
        let deadlineNs = DispatchTime.now().uptimeNanoseconds &+ UInt64(max(remainingMs, 100)) * 1_000_000

        let lock = NSLock()
        var finished = false
        var headerParsed = false
        var headerBuffer = Data()
        var bodyBytes: Int64 = 0
        var statusOk = true

        // 单次生效：内部状态全部在锁内读写，completion 只回调一次
        func finish(requireBody: Bool) {
            lock.lock()
            let shouldFinish = !finished
            if shouldFinish { finished = true }
            let bytes = bodyBytes
            let ok = statusOk && (!requireBody || bytes > 0)
            lock.unlock()
            guard shouldFinish else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            completion(bytes, ok)
        }

        let timeout = DispatchWorkItem {
            finish(requireBody: true)
        }
        timeoutQueue.asyncAfter(deadline: .now() + .milliseconds(max(100, remainingMs)), execute: timeout)

        // 2 秒零字节看门狗：连接启动后 2 秒内仍未收到任何 body 字节，判定为死连接并立即取消，
        // 直接以 (0, false) 结束当前连接，不必在黑洞 IP 上白等剩余测速时长。
        let zeroByteWatchdog = DispatchWorkItem {
            lock.lock()
            let alreadyFinished = finished
            let bytesSoFar = bodyBytes
            lock.unlock()
            if alreadyFinished || bytesSoFar > 0 { return }
            timeout.cancel()
            finish(requireBody: true)
        }
        timeoutQueue.asyncAfter(deadline: .now() + .milliseconds(2000), execute: zeroByteWatchdog)

        func receiveLoop() {
            lock.lock()
            let done = finished
            lock.unlock()
            if done { return }

            connection.receive(minimumIncompleteLength: 1, maximumLength: 131_072) { data, _, isComplete, error in
                lock.lock()
                if finished {
                    lock.unlock()
                    return
                }
                var badStatus = false
                var oversizedHeader = false
                if let data = data, !data.isEmpty {
                    if !headerParsed {
                        headerBuffer.append(data)
                        if let sepRange = headerBuffer.range(of: Data("\r\n\r\n".utf8)) {
                            let headerData = headerBuffer[..<sepRange.lowerBound]
                            let headerStr = String(data: headerData, encoding: .utf8) ?? ""
                            let firstLine = headerStr.components(separatedBy: "\r\n").first ?? ""
                            let parts = firstLine.split(separator: " ")
                            if parts.count >= 2, let code = Int(parts[1]), !(200...299).contains(code) {
                                statusOk = false
                                badStatus = true
                            } else {
                                let remainder = headerBuffer.distance(from: sepRange.upperBound, to: headerBuffer.endIndex)
                                if remainder > 0 {
                                    bodyBytes += Int64(remainder)
                                }
                                headerParsed = true
                                headerBuffer.removeAll(keepingCapacity: false)
                            }
                        } else if headerBuffer.count > 65536 {
                            oversizedHeader = true
                        }
                    } else {
                        bodyBytes += Int64(data.count)
                    }
                }
                lock.unlock()

                if badStatus || oversizedHeader {
                    timeout.cancel()
                    finish(requireBody: false)
                    return
                }

                // 到期或已取消时立刻退出 receive 循环
                let now = DispatchTime.now().uptimeNanoseconds
                if now >= deadlineNs || isCancelled() {
                    timeout.cancel()
                    finish(requireBody: true)
                    return
                }

                if isComplete || error != nil {
                    timeout.cancel()
                    finish(requireBody: false)
                    return
                }
                receiveLoop()
            }
        }

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let req =
                    "GET \(downloadPath) HTTP/1.1\r\n" +
                    "Host: \(hostName)\r\n" +
                    "User-Agent: Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15\r\n" +
                    "Accept: */*\r\n" +
                    "Connection: close\r\n\r\n"
                connection.send(content: Data(req.utf8), completion: .contentProcessed { sendErr in
                    if sendErr != nil {
                        timeout.cancel()
                        finish(requireBody: false)
                        return
                    }
                    receiveLoop()
                })
            case .failed, .cancelled:
                timeout.cancel()
                finish(requireBody: true)
            default:
                break
            }
        }

        connection.start(queue: downloadQueue)
    }
}
