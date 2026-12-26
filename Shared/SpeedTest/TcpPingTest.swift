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

    /// 超时计时器放在独立的全局队列上，保证 pingQueue 繁忙（哪怕被网络回调占满）时也能按时触发
    private static let timeoutQueue = DispatchQueue.global(qos: .utility)

    /// 对指定 IP 执行 count 次 TCP 连接测试
    /// - Parameter fastFail: 首次探测失败（index == 0 且超时/失败）时立即结束，不再浪费剩余重试等待死 IP
    static func ping(
        ip: String,
        port: Int = 443,
        count: Int = 3,
        timeoutMs: Int = 600,
        fastFail: Bool = true,
        isCancelled: @escaping () -> Bool = { false },
        completion: @escaping (PingResult) -> Void
    ) {
        let totalCount = max(1, count)
        let lock = NSLock()
        var latencies: [Double] = []
        latencies.reserveCapacity(totalCount)
        var finished = false

        func finish() {
            lock.lock()
            let shouldFinish = !finished
            if shouldFinish { finished = true }
            let snapshot = latencies
            lock.unlock()
            guard shouldFinish else { return }

            let received = snapshot.count
            let loss = totalCount > 0 ? ((Double(totalCount - received) / Double(totalCount)) * 10000).rounded() / 100 : 0.0
            let avg = received > 0 ? ((snapshot.reduce(0, +) / Double(received)) * 100).rounded() / 100 : 0.0
            let minVal = snapshot.min().map { ($0 * 100).rounded() / 100 } ?? 0.0
            let maxVal = snapshot.max().map { ($0 * 100).rounded() / 100 } ?? 0.0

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
            singleTcpPing(ip: ip, port: port, timeoutMs: timeoutMs, isCancelled: isCancelled) { ms in
                if let ms = ms {
                    lock.lock()
                    latencies.append(ms)
                    lock.unlock()
                } else if index == 0 && fastFail {
                    // 首次探测就失败：快速失败，直接收尾（不再对死 IP 多等 2 次超时）
                    finish()
                    return
                }
                next(index + 1)
            }
        }

        next(0)
    }

    private static func singleTcpPing(
        ip: String,
        port: Int,
        timeoutMs: Int,
        isCancelled: @escaping () -> Bool,
        completion: @escaping (Double?) -> Void
    ) {
        let effectiveTimeout = max(50, timeoutMs)
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            completion(nil)
            return
        }

        let host = NWEndpoint.Host(ip)
        let connection = NWConnection(host: host, port: nwPort, using: .tcp)
        let startTime = DispatchTime.now().uptimeNanoseconds

        let lock = NSLock()
        var finished = false

        // 单次生效：无论 .ready / .failed / .waiting / timeout / 取消，completion 只回调一次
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
        // 独立全局队列触发超时，保证回调队列繁忙时也能按时返回
        timeoutQueue.asyncAfter(deadline: .now() + .milliseconds(effectiveTimeout), execute: timeout)

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                timeout.cancel()
                let elapsedNs = DispatchTime.now().uptimeNanoseconds &- startTime
                let ms = Double(elapsedNs) / 1_000_000.0
                let rounded = (ms * 100).rounded() / 100
                finish(rounded > 9999 ? nil : rounded)
            case .waiting:
                // 等待网络恢复时不立即失败；若已取消或已超过超时时间，则立刻结束避免悬挂
                let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds &- startTime) / 1_000_000.0
                if isCancelled() || elapsedMs >= Double(effectiveTimeout) {
                    timeout.cancel()
                    finish(nil)
                }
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
