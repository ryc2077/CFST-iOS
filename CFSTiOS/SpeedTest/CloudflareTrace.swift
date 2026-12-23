import Foundation
import Network
import os

/// Cloudflare /cdn-cgi/trace 机房代码 (Colo) 探测（iOS 12.0+ 纯回调实现）
enum CloudflareTrace {
    private static let hostName = "speed.cloudflare.com"
    private static let traceQueue = DispatchQueue(label: "com.cfst.ios.trace", attributes: .concurrent)
    /// 超时计时器独立队列，保证 traceQueue 繁忙时也能按时完成
    private static let timeoutQueue = DispatchQueue.global(qos: .utility)
    private static let coloRegex = try? NSRegularExpression(pattern: "(?m)^colo=([A-Z0-9]+)")

    static func getRegionCode(ip: String, timeoutMs: Int = 2500, completion: @escaping (String) -> Void) {
        guard let port = NWEndpoint.Port(rawValue: 80) else {
            completion("N/A")
            return
        }

        let connection = NWConnection(host: NWEndpoint.Host(ip), port: port, using: .tcp)
        let lock = NSLock()
        var finished = false
        var buffer = Data()

        // buffer 可能在 receive 回调（traceQueue）与 timeout（全局队列）之间共享，统一加锁读写
        func snapshotColo() -> String {
            lock.lock()
            let data = buffer
            lock.unlock()
            return parseColo(from: data)
        }

        func isFinished() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return finished
        }

        // 单次生效：保证 completion 只回调一次
        func finish(_ value: String) {
            lock.lock()
            let shouldFinish = !finished
            if shouldFinish { finished = true }
            lock.unlock()
            guard shouldFinish else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            completion(value)
        }

        let timeout = DispatchWorkItem {
            finish(snapshotColo())
        }
        timeoutQueue.asyncAfter(deadline: .now() + .milliseconds(max(100, timeoutMs)), execute: timeout)

        func receiveMore() {
            if isFinished() { return }
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
                lock.lock()
                let alreadyFinished = finished
                var colo = "N/A"
                var bufferCount = buffer.count
                if !alreadyFinished, let data = data, !data.isEmpty {
                    buffer.append(data)
                    bufferCount = buffer.count
                    colo = parseColo(from: buffer)
                }
                lock.unlock()
                if alreadyFinished { return }

                if colo != "N/A" {
                    timeout.cancel()
                    finish(colo)
                    return
                }
                if isComplete || error != nil || bufferCount > 16384 {
                    timeout.cancel()
                    finish(snapshotColo())
                    return
                }
                receiveMore()
            }
        }

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let req =
                    "GET /cdn-cgi/trace HTTP/1.1\r\n" +
                    "Host: \(hostName)\r\n" +
                    "User-Agent: Mozilla/5.0\r\n" +
                    "Connection: close\r\n\r\n"
                connection.send(content: Data(req.utf8), completion: .contentProcessed { sendErr in
                    if sendErr != nil {
                        timeout.cancel()
                        finish("N/A")
                        return
                    }
                    receiveMore()
                })
            case .failed, .cancelled:
                timeout.cancel()
                finish("N/A")
            default:
                break
            }
        }

        connection.start(queue: traceQueue)
    }

    private static func parseColo(from data: Data) -> String {
        guard !data.isEmpty, let text = String(data: data, encoding: .utf8),
              let regex = coloRegex else {
            return "N/A"
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        if let match = regex.firstMatch(in: text, options: [], range: range),
           match.numberOfRanges >= 2,
           let r = Range(match.range(at: 1), in: text) {
            return String(text[r]).uppercased()
        }
        return "N/A"
    }
}
