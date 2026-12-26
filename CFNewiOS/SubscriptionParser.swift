import Foundation
import Yams

/// byjoey/cfnew 订阅解析器。
///
/// 支持：
/// 1. Base64 / V2Ray 订阅（`vless://` WS、`trojan://` WS 分享链接，Base64 编码或明文多行）
/// 2. sing-box JSON 订阅（`outbounds` 中 `type=vless/trojan` 且 `transport.type=ws`）
/// 3. Clash YAML 订阅（`proxies` 中 `type=vless/trojan`、`network: ws`）
/// 4. 用户直接粘贴的单个/多个 `vless://` 或 `trojan://` 链接
///
/// cfnew 的 XHTTP 节点会被识别并跳过，并通过 `ParsedSubscription.xhttpHint` 给出中文提示。
enum SubscriptionParser {

    enum UriOutcome {
        case node(CfNewNode)
        case xhttp
        case invalid(String)
    }

    // MARK: - 入口：自动识别格式

    static func parse(_ rawContent: String) -> ParsedSubscription {
        let trimmed = rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return ParsedSubscription(format: "empty", warning: "订阅内容为空") }

        // 1) sing-box JSON
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if let parsed = parseJSONSafe(trimmed) { return parsed }
        }
        // 2) Clash YAML
        if looksLikeClashYAML(trimmed) {
            return parseClashYAML(trimmed)
        }
        // 3) 明文 URI 列表（直接粘贴）
        if containsUriScheme(trimmed) {
            return parseUriLines(trimmed, format: "uri")
        }
        // 4) Base64 包装（V2Ray 订阅 / Base64 的 sing-box JSON）
        if let decoded = decodeBase64Text(trimmed) {
            let d = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            if d.hasPrefix("{") || d.hasPrefix("[") {
                if let parsed = parseJSONSafe(d) {
                    var copy = parsed
                    if copy.format.isEmpty { copy.format = "sing-box JSON" }
                    return copy
                }
            }
            if looksLikeClashYAML(d) {
                var parsed = parseClashYAML(d)
                parsed.format = "Clash YAML (base64)"
                return parsed
            }
            if containsUriScheme(d) {
                return parseUriLines(d, format: "v2ray-base64")
            }
        }
        return ParsedSubscription(
            format: "unknown",
            warning: "无法识别订阅内容：请确认链接返回的是 Base64/V2Ray、sing-box JSON 或 Clash YAML 订阅"
        )
    }

    private static func containsUriScheme(_ text: String) -> Bool {
        text.lowercased().contains("vless://") || text.lowercased().contains("trojan://")
    }

    private static func looksLikeClashYAML(_ text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: "(?m)^\\s*proxies\\s*:") else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let hasProxies = regex.firstMatch(in: text, range: range) != nil
        return hasProxies && (text.contains("type:") || text.contains("type :") || text.contains("{"))
    }

    // MARK: - 明文 URI 列表

    static func parseUriLines(_ text: String, format: String = "uri") -> ParsedSubscription {
        var nodes: [CfNewNode] = []
        var xhttp = 0
        var invalid = 0
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{FEFF}", with: "")
            if line.isEmpty || line.hasPrefix("#") { continue }
            let lower = line.lowercased()
            if !lower.hasPrefix("vless://") && !lower.hasPrefix("trojan://") { continue }
            switch parseUri(line) {
            case .node(let node): nodes.append(node)
            case .xhttp: xhttp += 1
            case .invalid: invalid += 1
            }
        }
        return ParsedSubscription(
            nodes: nodes,
            xhttpSkipped: xhttp,
            invalidSkipped: invalid,
            format: format,
            warning: nodes.isEmpty ? "订阅里没有可用的 VLESS/Trojan WS 节点" : nil
        )
    }

    // MARK: - 单条 URI 解析

    static func parseUri(_ uri: String) -> UriOutcome {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let schemeRange = trimmed.range(of: "://") else { return .invalid("unsupported scheme") }
        let scheme = String(trimmed[trimmed.startIndex..<schemeRange.lowerBound]).lowercased()
        if scheme != "vless" && scheme != "trojan" { return .invalid("unsupported scheme") }
        let afterScheme = String(trimmed[schemeRange.upperBound...])
        if afterScheme.isEmpty { return .invalid("empty body") }

        let remarkRaw: String
        let mainAndQuery: String
        if let hashIdx = afterScheme.firstIndex(of: "#") {
            remarkRaw = String(afterScheme[afterScheme.index(after: hashIdx)...])
            mainAndQuery = String(afterScheme[..<hashIdx])
        } else {
            remarkRaw = ""
            mainAndQuery = afterScheme
        }

        let query: String
        let authority: String
        if let qIdx = mainAndQuery.firstIndex(of: "?") {
            query = String(mainAndQuery[mainAndQuery.index(after: qIdx)...])
            authority = String(mainAndQuery[..<qIdx])
        } else {
            query = ""
            authority = mainAndQuery
        }

        let userInfoRaw: String
        let hostPortRaw: String
        if let atIdx = authority.lastIndex(of: "@") {
            userInfoRaw = String(authority[..<atIdx])
            hostPortRaw = String(authority[authority.index(after: atIdx)...])
        } else {
            userInfoRaw = ""
            hostPortRaw = authority
        }
        var hostPort = hostPortRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        while hostPort.hasSuffix("/") { hostPort.removeLast() }
        if hostPort.isEmpty { return .invalid("missing server") }

        guard let (host, port) = splitHostPort(hostPort) else { return .invalid("bad host:port") }
        let params = parseQuery(query)
        func p(_ keys: String...) -> String {
            for k in keys {
                if let v = params[k], !v.isEmpty { return v }
            }
            return ""
        }

        let transport = p("type", "network", "net").lowercased()
        switch transport {
        case "", "ws", "websocket": break
        case "xhttp", "splithttp": return .xhttp
        default: return .invalid("unsupported transport: \(transport)")
        }

        var security = p("security").lowercased()
        if security.isEmpty {
            if scheme == "trojan" {
                security = "tls"
            } else if !p("sni", "peer").isEmpty {
                security = "tls"
            } else {
                security = "none"
            }
        }
        if security != "tls" && security != "none" { return .invalid("unsupported security: \(security)") }

        let sni = p("sni", "peer", "serverName")
        let wsHost = p("host")
        let rawPath = p("path")
        let path = rawPath.isEmpty ? "/" : rawPath
        let alpn = p("alpn").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let fp = p("fp", "fingerprint")
        let flow = p("flow")
        let allowRaw = p("allowInsecure", "insecure", "skip-cert-verify").lowercased()
        let allowInsecure = allowRaw == "1" || allowRaw == "true" || allowRaw == "yes"
        let userInfo = urlDecode(userInfoRaw)
        let remark = urlDecode(remarkRaw).trimmingCharacters(in: .whitespacesAndNewlines)

        let proxyProtocol: ProxyProtocol = (scheme == "vless") ? .vless : .trojan
        if userInfo.isEmpty { return .invalid("missing credentials") }

        var node = CfNewNode(
            remark: remark.isEmpty ? ((scheme == "vless") ? "VLESS · \(host)" : "Trojan · \(host)") : remark,
            proxyProtocol: proxyProtocol,
            server: host,
            port: port
        )
        node.uuid = (proxyProtocol == .vless) ? userInfo : ""
        node.password = (proxyProtocol == .trojan) ? userInfo : ""
        node.sni = sni
        node.wsHost = wsHost
        node.wsPath = path
        node.alpn = alpn
        node.fingerprint = fp
        node.flow = flow
        node.allowInsecure = allowInsecure
        node.security = security
        node.sourceUri = trimmed
        return .node(node)
    }

    private static func splitHostPort(_ hostPort: String) -> (String, Int)? {
        if hostPort.hasPrefix("[") {
            guard let close = hostPort.firstIndex(of: "]") else { return nil }
            let host = String(hostPort[hostPort.index(after: hostPort.startIndex)..<close])
            if host.isEmpty { return nil }
            let rest = String(hostPort[hostPort.index(after: close)...])
            if rest.hasPrefix(":") {
                guard let port = Int(rest.dropFirst()), (1...65535).contains(port) else { return nil }
                return (host, port)
            }
            return (host, 443)
        }
        let colons = hostPort.filter { $0 == ":" }.count
        if colons == 0 { return (hostPort, 443) }
        if colons > 1 { return nil }
        let parts = hostPort.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let port = Int(parts[1]), (1...65535).contains(port), !parts[0].isEmpty else {
            return nil
        }
        return (String(parts[0]), port)
    }

    private static func parseQuery(_ query: String) -> [String: String] {
        if query.isEmpty { return [:] }
        var result: [String: String] = [:]
        for pair in query.split(separator: "&", omittingEmptySubsequences: true) {
            let pairStr = String(pair)
            if let idx = pairStr.firstIndex(of: "=") {
                let key = String(pairStr[..<idx]).trimmingCharacters(in: .whitespaces).lowercased()
                let rawValue = String(pairStr[pairStr.index(after: idx)...])
                result[key] = urlDecode(rawValue)
            } else {
                result[pairStr.lowercased()] = ""
            }
        }
        return result
    }

    private static func urlDecode(_ value: String) -> String {
        if value.isEmpty { return "" }
        return value.removingPercentEncoding ?? value
    }

    // MARK: - sing-box JSON

    private static func parseJSONSafe(_ text: String) -> ParsedSubscription? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        var outbounds: [[String: Any]] = []
        if let arr = obj as? [Any] {
            for item in arr {
                if let dict = item as? [String: Any] { outbounds.append(dict) }
            }
        } else if let dict = obj as? [String: Any] {
            if let arr = dict["outbounds"] as? [Any] {
                for item in arr {
                    if let ob = item as? [String: Any] { outbounds.append(ob) }
                }
            } else if (dict["type"] as? String)?.isEmpty == false {
                outbounds.append(dict)
            } else {
                return nil
            }
        } else {
            return nil
        }
        return parseSingBoxOutbounds(outbounds)
    }

    static func parseSingBoxOutbounds(_ outbounds: [[String: Any]]) -> ParsedSubscription {
        var nodes: [CfNewNode] = []
        var xhttp = 0
        var invalid = 0

        for ob in outbounds {
            let type = (ob["type"] as? String ?? "").lowercased()
            if type != "vless" && type != "trojan" { continue }
            let server = (ob["server"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            let port = intValue(ob["server_port"]) ?? intValue(ob["port"]) ?? 443
            if server.isEmpty || !(1...65535).contains(port) {
                invalid += 1
                continue
            }
            let transport = ob["transport"] as? [String: Any]
            let transportType = (transport?["type"] as? String ?? "").lowercased()
            switch transportType {
            case "":
                // sing-box 的 vless/trojan 没有 transport 时是纯 TCP，这里不把它当 WS 节点
                invalid += 1
                continue
            case "ws":
                break
            case "xhttp", "splithttp":
                xhttp += 1
                continue
            default:
                invalid += 1
                continue
            }

            let headers = transport?["headers"] as? [String: Any]
            var wsHost = stringValue(headers?["Host"])
            if wsHost.isEmpty { wsHost = stringValue(headers?["host"]) }
            if wsHost.isEmpty { wsHost = stringValue(transport?["host"]) }
            var path = stringValue(transport?["path"])
            if path.isEmpty { path = "/" }

            let tls = ob["tls"] as? [String: Any]
            let tlsEnabled = boolValue(tls?["enabled"]) ?? false
            var sni = stringValue(tls?["server_name"])
            if sni.isEmpty { sni = stringValue(tls?["serverName"]) }
            let insecure = boolValue(tls?["insecure"]) ?? false
            var alpn: [String] = []
            if let alpnArr = tls?["alpn"] as? [Any] {
                for item in alpnArr {
                    let s = stringValue(item)
                    if !s.isEmpty { alpn.append(s) }
                }
            }
            let utls = tls?["utls"] as? [String: Any]
            let fp = stringValue(utls?["fingerprint"])
            let flow = stringValue(ob["flow"])
            var tag = stringValue(ob["tag"])
            if tag.isEmpty { tag = stringValue(ob["remarks"]) }
            let uuid = (type == "vless") ? stringValue(ob["uuid"]) : ""
            let password = (type == "trojan") ? stringValue(ob["password"]) : ""
            if (type == "vless" && uuid.isEmpty) || (type == "trojan" && password.isEmpty) {
                invalid += 1
                continue
            }
            var node = CfNewNode(
                remark: tag.isEmpty ? "\(type == "vless" ? "VLESS" : "Trojan") · \(server)" : tag,
                proxyProtocol: type == "vless" ? .vless : .trojan,
                server: server,
                port: port
            )
            node.uuid = uuid
            node.password = password
            node.sni = sni
            node.wsHost = wsHost
            node.wsPath = path
            node.alpn = alpn
            node.fingerprint = fp
            node.flow = flow
            node.allowInsecure = insecure
            node.security = tlsEnabled ? "tls" : "none"
            nodes.append(node)
        }
        return ParsedSubscription(
            nodes: nodes,
            xhttpSkipped: xhttp,
            invalidSkipped: invalid,
            format: "sing-box JSON",
            warning: nodes.isEmpty ? "sing-box 配置里没有可用的 VLESS/Trojan WS 出站" : nil
        )
    }

    // MARK: - Clash YAML（Yams）

    static func parseClashYAML(_ yamlText: String) -> ParsedSubscription {
        var nodes: [CfNewNode] = []
        var xhttp = 0
        var invalid = 0
        let loaded: Any?
        do {
            loaded = try Yams.load(yaml: yamlText)
        } catch {
            return ParsedSubscription(format: "Clash YAML", warning: "Clash YAML 解析失败：\(error.localizedDescription)")
        }
        guard let root = loaded as? [AnyHashable: Any] else {
            return ParsedSubscription(format: "Clash YAML", warning: "Clash YAML 根节点不是映射")
        }
        let proxies = (root["proxies"] as? [Any]) ?? []
        for rawProxy in proxies {
            guard let proxy = rawProxy as? [AnyHashable: Any] else { continue }
            let type = str(proxy, "type").lowercased()
            if type != "vless" && type != "trojan" { continue }
            var server = ""
            if let s = proxy["server"] as? String {
                server = s.trimmingCharacters(in: .whitespaces)
            } else if let list = proxy["server"] as? [Any], let first = list.first {
                server = "\(first)".trimmingCharacters(in: .whitespaces)
            }
            let port = intValue(proxy["port"]) ?? 443
            if server.isEmpty || !(1...65535).contains(port) {
                invalid += 1
                continue
            }
            let network = str(proxy, "network").lowercased()
            switch network {
            case "": invalid += 1; continue
            case "ws": break
            case "xhttp", "splithttp": xhttp += 1; continue
            default: invalid += 1; continue
            }
            let wsOpts = proxy["ws-opts"] as? [AnyHashable: Any]
            let wsHeaders = wsOpts?["headers"] as? [AnyHashable: Any]
            var wsHost = str(wsHeaders ?? [:], "Host")
            if wsHost.isEmpty { wsHost = str(wsHeaders ?? [:], "host") }
            if wsHost.isEmpty { wsHost = str(wsOpts ?? [:], "host") }
            var wsPath = str(wsOpts ?? [:], "path")
            if wsPath.isEmpty { wsPath = "/" }
            var sni = str(proxy, "servername")
            if sni.isEmpty { sni = str(proxy, "sni") }
            let skipVerify = boolValue(proxy["skip-cert-verify"]) ?? (str(proxy, "skip-cert-verify").lowercased() == "true")
            var alpn: [String] = []
            if let arr = proxy["alpn"] as? [Any] {
                alpn = arr.map { "\($0)".trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            } else if let s = proxy["alpn"] as? String {
                alpn = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
            let fp = str(proxy, "client-fingerprint")
            let flow = str(proxy, "flow")
            var tlsDisabled = false
            if let t = proxy["tls"] as? Bool {
                tlsDisabled = !t
            } else if let t = proxy["tls"] {
                tlsDisabled = ("\(t)".lowercased() == "false")
            }
            let uuid = str(proxy, "uuid")
            let password = str(proxy, "password")
            if (type == "vless" && uuid.isEmpty) || (type == "trojan" && password.isEmpty) {
                invalid += 1
                continue
            }
            let name = str(proxy, "name")
            var node = CfNewNode(
                remark: name.isEmpty ? "\(type == "vless" ? "VLESS" : "Trojan") · \(server)" : name,
                proxyProtocol: type == "vless" ? .vless : .trojan,
                server: server,
                port: port
            )
            node.uuid = uuid
            node.password = password
            node.sni = sni
            node.wsHost = wsHost
            node.wsPath = wsPath
            node.alpn = alpn
            node.fingerprint = fp
            node.flow = flow
            node.allowInsecure = skipVerify
            node.security = tlsDisabled ? "none" : "tls"
            nodes.append(node)
        }
        return ParsedSubscription(
            nodes: nodes,
            xhttpSkipped: xhttp,
            invalidSkipped: invalid,
            format: "Clash YAML",
            warning: nodes.isEmpty ? "Clash 配置里没有可用的 VLESS/Trojan WS 节点" : nil
        )
    }

    private static func str(_ dict: [AnyHashable: Any], _ key: String) -> String {
        guard let v = dict[key], !(v is NSNull) else { return "" }
        return "\(v)".trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stringValue(_ any: Any?) -> String {
        guard let any = any, !(any is NSNull) else { return "" }
        if let s = any as? String { return s }
        return "\(any)"
    }

    private static func intValue(_ any: Any?) -> Int? {
        guard let any = any, !(any is NSNull) else { return nil }
        if let n = any as? Int { return n }
        if let n = any as? NSNumber { return n.intValue }
        if let s = any as? String { return Int(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func boolValue(_ any: Any?) -> Bool? {
        guard let any = any, !(any is NSNull) else { return nil }
        if let b = any as? Bool { return b }
        if let s = any as? String {
            let lower = s.lowercased()
            if lower == "true" { return true }
            if lower == "false" { return false }
        }
        if let n = any as? NSNumber { return n.boolValue }
        return nil
    }

    // MARK: - 纯 Swift Base64 解码

    static func decodeBase64Text(_ input: String) -> String? {
        var cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned = cleaned.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while cleaned.hasSuffix("=") { cleaned.removeLast() }
        if cleaned.count < 4 { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
        if cleaned.rangeOfCharacter(from: allowed.inverted) != nil { return nil }
        var padded = cleaned
        let remainder = padded.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 { padded += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: padded), !data.isEmpty else { return nil }
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        for scalar in text.unicodeScalars {
            if scalar.value < 0x09 || (scalar.value >= 0x0E && scalar.value <= 0x1F) { return nil }
        }
        return text
    }
}
