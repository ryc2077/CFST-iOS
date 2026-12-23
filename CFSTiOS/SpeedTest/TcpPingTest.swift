import Foundation
import Network
import os

/// TCP Ping 测速模块（基于 Apple Network.framework，iOS 12.0+ 纯回调实现）
enum TcpPingTest {
    struct PingResult {
        let sent: Int
        let received: Int
        let packetLoss: Double   // 0.00 - 100.00
        let avgLatency: Double   // ms
        let minLatency: Double   // ms
        let maxLatency: Double   // ms
    }

    private static let pingQueue = DispatchQueue(label: "com.cfst.ios.tcpping", attributes: .concurrent)

    /// 对指定 IP 执行 count 次 TCP 连接测试
    static func ping(
        ip: String,
        port: Int = 443,
        count: Int = 3,
        timeoutMs: Int = 1000,
        isCancelled: @escaping () -> Bool = { false },
        completion: @escaping (PingResult) -> Void
    ) {
        let totalCount = max(1, count)
        var latencies: [Double] = []
        latencies.reserveCapacity(totalCount)

        func finish() {
            let received = latencies.count
            let loss = totalCount > 0 ? ((Double(totalCount - received) / Double(totalCount)) * 10000).rounded() / 100 : 0.0
            let avg = received > 0 ? ((latencies.reduce(0, +) / Double(received)) * 100).rounded() / 100 : 0.0
            let minVal = latencies.min().map { ($0 * 100).rounded() / 100 } ?? 0.0
            let maxVal = latencies.max().map { ($0 * 100).rounded() / 100 } ?? 0.0

            completion(PingResult(
                sent: totalCount,
                received: received,
                packetLoss: loss,
                avgLatency: avg,
                minLatency: minVal,
                maxLatency: maxVal
            ))
        }

        func next(_ index: Int) {
            if index >= totalCount || isCancelled() {
                finish()
                return
            }
            singleTcpPing(ip: ip, port: port, timeoutMs: timeoutMs) { ms in
                if let ms = ms {
                    latencies.append(ms)
                }
                next(index + 1)
            }
        }

        next(0)
    }

    private static func singleTcpPing(ip: String, port: Int, timeoutMs: Int, completion: @escaping (Double?) -> Void) {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            completion(nil)
            return
        }

        let host = NWEndpoint.Host(ip)
        let connection = NWConnection(host: host, port: nwPort, using: .tcp)
        let startTime = DispatchTime.now().uptimeNanoseconds

        let lock = NSLock()
        var finished = false

        func finish(_ value: Double?) {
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
            finish(nil)
        }
        pingQueue.asyncAfter(deadline: .now() + .milliseconds(max(50, timeoutMs)), execute: timeout)

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                timeout.cancel()
                let elapsedNs = DispatchTime.now().uptimeNanoseconds &- startTime
                let ms = Double(elapsedNs) / 1_000_000.0
                let rounded = (ms * 100).rounded() / 100
                finish(rounded > 9999 ? nil : rounded)
            case .failed, .cancelled:
                timeout.cancel()
                finish(nil)
            default:
                break
            }
        }

        connection.start(queue: pingQueue)
    }
}
