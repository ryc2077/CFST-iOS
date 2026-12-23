import Foundation
import Network
import os

/// TCP Ping 测速模块（基于 Apple Network.framework）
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

    static func ping(
        ip: String,
        port: Int = 443,
        count: Int = 3,
        timeoutMs: Int = 1000
    ) async -> PingResult {
        var latencies: [Double] = []
        latencies.reserveCapacity(count)

        for _ in 0..<count {
            if Task.isCancelled { break }
            if let ms = await singleTcpPing(ip: ip, port: port, timeoutMs: timeoutMs) {
                latencies.append(ms)
            }
        }

        let received = latencies.count
        let loss = count > 0 ? ((Double(count - received) / Double(count)) * 10000).rounded() / 100 : 0.0
        let avg = received > 0 ? ((latencies.reduce(0, +) / Double(received)) * 100).rounded() / 100 : 0.0
        let minVal = latencies.min().map { ($0 * 100).rounded() / 100 } ?? 0.0
        let maxVal = latencies.max().map { ($0 * 100).rounded() / 100 } ?? 0.0

        return PingResult(
            sent: count,
            received: received,
            packetLoss: loss,
            avgLatency: avg,
            minLatency: minVal,
            maxLatency: maxVal
        )
    }

    private static func singleTcpPing(ip: String, port: Int, timeoutMs: Int) async -> Double? {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            return nil
        }

        let host = NWEndpoint.Host(ip)
        let connection = NWConnection(host: host, port: nwPort, using: .tcp)
        let startTime = DispatchTime.now().uptimeNanoseconds

        return await withCheckedContinuation { continuation in
            let finished = OSAllocatedUnfairLock(initialState: false)

            func finish(_ value: Double?) {
                let shouldResume = finished.withLock { flag -> Bool in
                    if flag { return false }
                    flag = true
                    return true
                }
                guard shouldResume else { return }
                connection.stateUpdateHandler = nil
                connection.cancel()
                continuation.resume(returning: value)
            }

            let timeout = DispatchWorkItem {
                finish(nil)
            }
            pingQueue.asyncAfter(deadline: .now() + .milliseconds(timeoutMs), execute: timeout)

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
}
