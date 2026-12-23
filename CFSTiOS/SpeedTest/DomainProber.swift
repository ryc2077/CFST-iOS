import Foundation
import Network
import Security
import os

/// 目标域名 / 专属通道 (WebSocket) 全链路穿透校验
enum DomainProber {
    private static let probeQueue = DispatchQueue(label: "com.cfst.ios.prober", attributes: .concurrent)
    private static let cfErrorRegex = try? NSRegularExpression(
        pattern: "(?i)error\\s+10\\d{2}|dns\\s+points\\s+to\\s+prohibited\\s+ip"
    )

    /// 清洗用户输入域名，剥离协议头、路径与端口
    static func cleanDomain(_ raw: String) -> String {
        var domain = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if domain.lowercased().hasPrefix("http://") {
            domain = String(domain.dropFirst(7))
        } else if domain.lowercased().hasPrefix("https://") {
            domain = String(domain.dropFirst(8))
        }
        if let idx = domain.firstIndex(of: "/") { domain = String(domain[..<idx]) }
        if let idx = domain.firstIndex(of: "?") { domain = String(domain[..<idx]) }
        if let idx = domain.firstIndex(of: "#") { domain = String(domain[..<idx]) }
        if let idx = domain.firstIndex(of: ":") { domain = String(domain[..<idx]) }
        return domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 发起带 SNI 的真实 TLS + HTTPS 请求，验证是否到达 Cloudflare 边缘且无 10xx 错误
    static func probeDomain(ip: String, rawDomain: String, port: Int = 443) async -> Bool {
        let targetHost = cleanDomain(rawDomain)
        guard !targetHost.isEmpty else { return true }

        let request =
            "GET / HTTP/1.1\r\n" +
            "Host: \(targetHost)\r\n" +
            "User-Agent: Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15\r\n" +
            "Connection: close\r\n\r\n"

        guard let response = await sendTLSRequest(
            ip: ip,
            port: port,
            sniHost: targetHost,
            request: request,
            timeoutMs: 3000,
            maxBytes: 8192
        ) else {
            return false
        }

        let lower = response.lowercased()
        let hasCfIdentity = lower.contains("\r\ncf-ray:") ||
            (lower.contains("\r\nserver:") && lower.contains("cloudflare"))
        guard hasCfIdentity else { return false }

        if let regex = cfErrorRegex {
            let range = NSRange(response.startIndex..<response.endIndex, in: response)
            if regex.firstMatch(in: response, options: [], range: range) != nil {
                return false
            }
        }
        return true
    }

    /// WebSocket 专属通道穿透校验：判定 101 Switching Protocols 或 400 + Sec-WebSocket-Version
    static func probeWebSocket(ip: String, rawDomain: String, rawPath: String, port: Int = 443) async -> Bool {
        let targetHost = cleanDomain(rawDomain)
        guard !targetHost.isEmpty else { return true }

        var path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.isEmpty { path = "/" }
        if !path.hasPrefix("/") { path = "/\(path)" }

        let request =
            "GET \(path) HTTP/1.1\r\n" +
            "Host: \(targetHost)\r\n" +
            "Upgrade: websocket\r\n" +
            "Connection: Upgrade\r\n" +
            "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n" +
            "Sec-WebSocket-Version: 13\r\n" +
            "User-Agent: Mozilla/5.0\r\n\r\n"

        guard let response = await sendTLSRequest(
            ip: ip,
            port: port,
            sniHost: targetHost,
            request: request,
            timeoutMs: 2500,
            maxBytes: 4096
        ) else {
            return false
        }

        let lines = response.components(separatedBy: "\r\n")
        guard let statusLine = lines.first else { return false }
        let parts = statusLine.split(separator: " ")
        guard parts.count >= 2, let statusCode = Int(parts[1]) else { return false }

        if statusCode == 101 {
            return true
        }
        if statusCode == 400 && response.lowercased().contains("sec-websocket-version:") {
            return true
        }
        return false
    }

    // MARK: - Private TLS Helper

    private static func sendTLSRequest(
        ip: String,
        port: Int,
        sniHost: String,
        request: String,
        timeoutMs: Int,
        maxBytes: Int
    ) async -> String? {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            return nil
        }

        let tlsOptions = NWProtocolTLS.Options()
        sniHost.withCString { cStr in
            sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, cStr)
        }
        let params = NWParameters(tls: tlsOptions, tcp: NWProtocolTCP.Options())
        let connection = NWConnection(host: NWEndpoint.Host(ip), port: nwPort, using: params)

        return await withCheckedContinuation { continuation in
            let finished = OSAllocatedUnfairLock(initialState: false)
            var buffer = Data()

            func finish(_ value: String?) {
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
                if !buffer.isEmpty, let text = String(data: buffer, encoding: .utf8) {
                    finish(text)
                } else {
                    finish(nil)
                }
            }
            probeQueue.asyncAfter(deadline: .now() + .milliseconds(timeoutMs), execute: timeout)

            func receiveMore() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isComplete, error in
                    if let data, !data.isEmpty {
                        buffer.append(data)
                    }
                    let hasHeaderEnd = buffer.range(of: Data("\r\n\r\n".utf8)) != nil
                    if isComplete || error != nil || buffer.count >= maxBytes || hasHeaderEnd {
                        // 对于 HTTPS 模式再多读一点 body 检查 10xx 错误（不超过 maxBytes）
                        if !isComplete && error == nil && hasHeaderEnd && buffer.count < 4096 && maxBytes > 4096 {
                            receiveMore()
                            return
                        }
                        timeout.cancel()
                        finish(String(data: buffer, encoding: .utf8) ?? String(decoding: buffer, as: UTF8.self))
                        return
                    }
                    receiveMore()
                }
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.send(content: Data(request.utf8), completion: .contentProcessed { sendErr in
                        if sendErr != nil {
                            timeout.cancel()
                            finish(nil)
                            return
                        }
                        receiveMore()
                    })
                case .failed, .cancelled:
                    timeout.cancel()
                    finish(nil)
                default:
                    break
                }
            }

            connection.start(queue: probeQueue)
        }
    }
}
