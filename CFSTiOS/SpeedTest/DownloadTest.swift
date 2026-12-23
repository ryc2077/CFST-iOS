import Foundation
import Network
import os

/// 下载速度测试模块（直连指定 IP + HTTP Host: speed.cloudflare.com + 128KB 缓冲循环拉取）
/// iOS 12.0+ 纯回调实现
enum DownloadTest {
    private static let hostName = "speed.cloudflare.com"
    private static let downloadPath = "/__down?bytes=50000000"
    private static let downloadQueue = DispatchQueue(label: "com.cfst.ios.download", attributes: .concurrent)

    /// 执行下载测速，返回 MB/s
    static func testDownloadSpeed(
        ip: String,
        testDurationMs: Int = 10000,
        isCancelled: @escaping () -> Bool = { false },
        completion: @escaping (Double) -> Void
    ) {
        let startNs = DispatchTime.now().uptimeNanoseconds
        let deadlineNs = startNs &+ UInt64(max(testDurationMs, 1000)) * 1_000_000
        var totalBytes: Int64 = 0

        func finish() {
            let elapsedNs = DispatchTime.now().uptimeNanoseconds &- startNs
            let elapsedMs = Double(elapsedNs) / 1_000_000.0
            guard elapsedMs > 0, totalBytes > 0 else {
                completion(0.0)
                return
            }
            let speedBps = (Double(totalBytes) * 1000.0) / elapsedMs
            let speedMBps = speedBps / (1024.0 * 1024.0)
            completion((speedMBps * 100).rounded() / 100)
        }

        func step() {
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
            downloadSingleConnection(ip: ip, remainingMs: remainingMs) { bytes, ok in
                totalBytes += bytes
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
        completion: @escaping (Int64, Bool) -> Void
    ) {
        guard let port = NWEndpoint.Port(rawValue: 80) else {
            completion(0, false)
            return
        }

        let connection = NWConnection(host: NWEndpoint.Host(ip), port: port, using: .tcp)

        let lock = NSLock()
        var finished = false
        var headerParsed = false
        var headerBuffer = Data()
        var bodyBytes: Int64 = 0
        var statusOk = true

        func finish(ok: Bool) {
            lock.lock()
            let shouldFinish = !finished
            if shouldFinish { finished = true }
            lock.unlock()
            guard shouldFinish else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            completion(bodyBytes, ok)
        }

        let timeout = DispatchWorkItem {
            finish(ok: statusOk && bodyBytes > 0)
        }
        downloadQueue.asyncAfter(deadline: .now() + .milliseconds(max(100, remainingMs)), execute: timeout)

        func receiveLoop() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 131_072) { data, _, isComplete, error in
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
                                timeout.cancel()
                                finish(ok: false)
                                return
                            }
                            let remainder = headerBuffer.count - sepRange.upperBound
                            if remainder > 0 {
                                bodyBytes += Int64(remainder)
                            }
                            headerParsed = true
                            headerBuffer.removeAll(keepingCapacity: false)
                        }
                    } else {
                        bodyBytes += Int64(data.count)
                    }
                }

                if isComplete || error != nil {
                    timeout.cancel()
                    finish(ok: statusOk)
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
                        finish(ok: false)
                        return
                    }
                    receiveLoop()
                })
            case .failed, .cancelled:
                timeout.cancel()
                finish(ok: statusOk && bodyBytes > 0)
            default:
                break
            }
        }

        connection.start(queue: downloadQueue)
    }
}
