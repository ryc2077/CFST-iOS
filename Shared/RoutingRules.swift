import Foundation

/// 分流规则预设 + 自定义扩展规则解析。
///
/// 所有解析结果都是纯数据（不依赖平台），非法行不会被当作规则（不会让 sing-box 配置校验失败），
/// 统一放进 `ParsedRules.ignored` 供设置页提示。
enum RoutingRules {

    /// 常用中国大陆域名后缀（绕过中国大陆预设直连）
    static let cnDomains: [String] = RoutingPresetDomains.cnDomains

    /// 常用直连友好的海外服务（「大陆 + 常用服务直连」预设额外加入）
    static let directFriendlyDomains: [String] = RoutingPresetDomains.directFriendlyDomains

    struct ParsedRules {
        var domains: [String] = []
        var cidrs: [String] = []
        var ignored: [String] = []

        var totalValid: Int { domains.count + cidrs.count }
        var isEmpty: Bool { domains.isEmpty && cidrs.isEmpty }
    }

    static func presetDomains(_ preset: RoutingPreset) -> [String] {
        switch preset {
        case .bypassChina: return cnDomains
        case .chinaPlusDirect: return dedupe(cnDomains + directFriendlyDomains)
        case .lanOnly, .global: return []
        }
    }

    private static let maxRules = 2000

    private static func dedupe(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in list where seen.insert(item).inserted {
            out.append(item)
        }
        return out
    }

    /// 解析自定义规则文本（逗号或换行分隔）：
    /// - 域名 → 域名后缀（命中本身及所有子域名），自动转小写 / 去掉开头的 `.` 或 `*.` / IDN 转 punycode
    /// - 单个 IP 或 CIDR → 规范化为 `ip/prefix`（IPv4 默认 /32，IPv6 默认 /128）
    /// - 其它非法内容会被忽略并记录到 `ignored`
    static func parseRules(_ text: String) -> ParsedRules {
        var result = ParsedRules()
        var seenDomains = Set<String>()
        var seenCidrs = Set<String>()

        let tokens = text.components(separatedBy: CharacterSet(charactersIn: ",，;；\n\r"))
        for raw in tokens {
            let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if token.isEmpty { continue }
            if token.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
                result.ignored.append(token)
                continue
            }

            let ipLike = token.contains(":") || isIpv4Like(token)
            if ipLike {
                let normalized = token.contains(":") ? normalizeIpv6(token) : normalizeIpv4(token)
                if let normalized = normalized {
                    if seenCidrs.insert(normalized).inserted && result.cidrs.count < maxRules {
                        result.cidrs.append(normalized)
                    }
                } else {
                    result.ignored.append(token)
                }
            } else {
                let domain = normalizeDomain(token)
                if let domain = domain {
                    if seenDomains.insert(domain).inserted && result.domains.count < maxRules {
                        result.domains.append(domain)
                    }
                } else {
                    result.ignored.append(token)
                }
            }
        }
        return result
    }

    private static func isIpv4Like(_ token: String) -> Bool {
        for ch in token.unicodeScalars {
            let v = ch.value
            if (v >= 48 && v <= 57) || v == 46 || v == 47 { continue }
            return false
        }
        return !token.isEmpty
    }

    private static func normalizeIpv4(_ token: String) -> String? {
        let slash = token.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if slash.count > 2 { return nil }
        let parts = slash[0].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if parts.count != 4 { return nil }
        var nums: [Int] = []
        for part in parts {
            if part.isEmpty || part.count > 3 { return nil }
            guard let n = Int(part), n >= 0, n <= 255 else { return nil }
            nums.append(n)
        }
        var prefix = 32
        if slash.count == 2 {
            guard let p = Int(slash[1]), p >= 0, p <= 32 else { return nil }
            prefix = p
        }
        return "\(nums.map(String.init).joined(separator: "."))/\(prefix)"
    }

    private static func normalizeIpv6(_ token: String) -> String? {
        let allowed = CharacterSet(charactersIn: "0123456789abcdefABCDEF:./")
        if token.rangeOfCharacter(from: allowed.inverted) != nil { return nil }
        let slash = token.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if slash.count > 2 { return nil }
        let addr = slash[0]
        if !addr.contains(":") { return nil }
        var prefix = 128
        if slash.count == 2 {
            guard let p = Int(slash[1]), p >= 0, p <= 128 else { return nil }
            prefix = p
        }
        var storage = [UInt8](repeating: 0, count: 16)
        let ok = storage.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            return inet_pton(AF_INET6, addr, base) == 1
        }
        guard ok else { return nil }
        var canonical = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let converted = storage.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            return inet_ntop(AF_INET6, base, &canonical, socklen_t(INET6_ADDRSTRLEN)) != nil
        }
        guard converted else { return nil }
        let host = String(cString: canonical).lowercased()
        return "\(host)/\(prefix)"
    }

    private static func normalizeDomain(_ token: String) -> String? {
        var t = token.trimmingCharacters(in: .whitespaces).lowercased()
        if t.hasPrefix("*.") { t.removeFirst(2) }
        while t.hasPrefix(".") { t.removeFirst() }
        if t.isEmpty || t.count > 253 { return nil }
        if t.contains("/") || t.contains(":") || t.contains("@") { return nil }
        if t.unicodeScalars.contains(where: { $0.value > 127 }) {
            // IDN 转 punycode：Foundation 的 URL 解析会把非 ASCII 主机名转换为 xn-- 形式
            guard let host = URL(string: "http://\(t)")?.host, !host.isEmpty else { return nil }
            t = host.lowercased()
        }
        guard isValidDomain(t) else { return nil }
        if t.allSatisfy({ $0.isNumber || $0 == "." }) { return nil }
        return t
    }

    private static func isValidDomain(_ t: String) -> Bool {
        let labels = t.split(separator: ".", omittingEmptySubsequences: false)
        if labels.isEmpty { return false }
        for label in labels {
            if label.isEmpty || label.count > 63 { return false }
            for scalar in label.unicodeScalars {
                let v = scalar.value
                let isLetter = v >= 97 && v <= 122
                let isDigit = v >= 48 && v <= 57
                let isHyphen = v == 45
                if !(isLetter || isDigit || isHyphen) { return false }
            }
            if label.hasPrefix("-") || label.hasSuffix("-") { return false }
        }
        return true
    }

    /// 根据预设 + 自定义扩展文本生成 `SingBoxConfigBuilder.RouteOptions`
    static func buildRouteOptions(
        preset: RoutingPreset,
        customDirectText: String = "",
        customProxyText: String = "",
        chinaCidrs: [String] = [],
        mtu: Int = 9000,
        preferIpv6: Bool = false,
        tunStack: String = "gvisor",
        logLevel: String = "info",
        remoteDnsMode: RemoteDnsMode = .googleDoh,
        useFakeIp: Bool = true
    ) -> SingBoxConfigBuilder.RouteOptions {
        let customDirect = parseRules(customDirectText)
        let customProxy = parseRules(customProxyText)
        var base: SingBoxConfigBuilder.RouteOptions
        switch preset {
        case .bypassChina:
            base = SingBoxConfigBuilder.RouteOptions(bypassLan: true, bypassChina: true, chinaCidrs: chinaCidrs, directDomains: cnDomains)
        case .chinaPlusDirect:
            base = SingBoxConfigBuilder.RouteOptions(bypassLan: true, bypassChina: true, chinaCidrs: chinaCidrs, directDomains: dedupe(cnDomains + directFriendlyDomains))
        case .lanOnly:
            base = SingBoxConfigBuilder.RouteOptions(bypassLan: true, bypassChina: false)
        case .global:
            base = SingBoxConfigBuilder.RouteOptions(bypassLan: false, bypassChina: false)
        }
        base.directDomains = dedupe(base.directDomains + customDirect.domains)
        base.directCidrs = customDirect.cidrs
        base.proxyDomains = customProxy.domains
        base.proxyCidrs = customProxy.cidrs
        base.mtu = mtu
        base.preferIpv6 = preferIpv6
        base.tunStack = TunStack.stackName(for: tunStack)
        base.logLevel = logLevel
        base.remoteDnsMode = remoteDnsMode
        base.useFakeIp = useFakeIp
        return base
    }

    /// 读取内置的中国大陆 IPv4 段（7456 条，随 App / 扩展资源打包）
    static func loadChinaCidrs() -> [String] {
        guard let url = Bundle.main.url(forResource: "china_ip_list", withExtension: "txt"),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        return parseIpList(content)
    }

    static func parseIpList(_ content: String) -> [String] {
        var out: [String] = []
        for line in content.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let trimmed = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{FEFF}", with: "")
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            out.append(trimmed)
        }
        return out
    }
}
