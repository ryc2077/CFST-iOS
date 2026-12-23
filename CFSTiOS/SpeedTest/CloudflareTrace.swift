import Foundation
import Network
import os

/// Cloudflare /cdn-cgi/trace 机房代码 (Colo) 探测（iOS 12.0+ 纯回调实现）
enum CloudflareTrace {
    private static let hostName = "speed.cloudflare.com"
    private static let traceQueue = DispatchQueue(label: "com.cfst.ios.trace", attributes: .concurrent)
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
            finish(parseColo(from: buffer))
        }
        traceQueue.asyncAfter(deadline: .now() + .milliseconds(max(100, timeoutMs)), execute: timeout)

        func receiveMore() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
                if let data = data, !data.isEmpty {
                    buffer.append(data)
                    let colo = parseColo(from: buffer)
                    if colo != "N/A" {
                        timeout.cancel()
                        finish(colo)
                        return
                    }
                }
                if isComplete || error != nil || buffer.count > 16384 {
                    timeout.cancel()
                    finish(parseColo(from: buffer))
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
