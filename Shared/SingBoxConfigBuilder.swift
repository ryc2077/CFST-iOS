import Foundation

/// 根据 (基础节点 + 优选 IP + 端口 + 分流规则/DNS 选项) 动态生成 sing-box 1.14 配置 JSON。
///
/// 生成后的配置通过 libbox `CommandServer.startOrReloadService(content, options)` 启动/热切换。
/// 代理 TAG 固定为 "cfnew-proxy"，切换 IP 时只需重新生成整份配置并 reload，无需重建 VPN 接口。
enum SingBoxConfigBuilder {

    static let tagProxy = "cfnew-proxy"
    static let tagDirect = "direct"
    static let tagDNSDirect = "dns-direct"
    static let tagDNSRemote = "dns-remote"
    static let tagDNSFake = "dns-fake"
    static let tagTunIn = "tun-in"
    static let tagMixedIn = "mixed-in"

    /// FakeIP 地址池，与 NekoBox 默认一致（198.18.0.0/15 / fc00::/18）
    static let fakeipInet4Range = "198.18.0.0/15"
    static let fakeipInet6Range = "fc00::/18"

    /// FakeIP 映射落盘到 libbox workingPath 下的这个文件（store_fakeip），热重载 / 重连后旧 FakeIP 仍能还原成域名
    static let fakeipCacheFile = "cfnew-cache.db"

    /// 远端 DNS 的域名形式（备选，对齐 NekoBox 默认 https://dns.google/dns-query）
    static let remoteDnsHost = "dns.google"
    static let remoteDnsServer = "8.8.8.8"
    static let remoteDnsServerName = "dns.google"
    static let remoteDnsPath = "/dns-query"
    static let directDnsServer = "223.5.5.5"

    /// `?ed=2048` 不是发给服务器的查询参数，而是 WS 早期数据（Sec-WebSocket-Protocol 头）
    static let earlyDataHeaderName = "Sec-WebSocket-Protocol"
    static let defaultMaxEarlyData = 2048

    /// WebSocket 升级（101 Switching Protocols）只能是 HTTP/1.1：绝不协商 h2/h3
    static let wsALPN: [String] = ["http/1.1"]

    /// TUN 接口地址（sing-box 官方文档默认值）
    static let tunInet4Address = "172.19.0.1/30"
    static let tunInet6Address = "fdfe:dcba:9876::1/126"

    struct WsEndpoint {
        let path: String
        let maxEarlyData: Int?
        let earlyDataHeaderName: String?
    }

    /// 解析节点 WS path：把 `?ed=2048` 提取成 sing-box 的 `max_early_data` + `early_data_header_name: Sec-WebSocket-Protocol`
    static func parseWsEndpoint(_ rawPath: String) -> WsEndpoint {
        let raw = rawPath.isEmpty ? "/" : rawPath
        guard let qIdx = raw.firstIndex(of: "?") else {
            return WsEndpoint(path: raw, maxEarlyData: nil, earlyDataHeaderName: nil)
        }
        let pathname = String(raw[raw.startIndex..<qIdx])
        let query = String(raw[raw.index(after: qIdx)...])
        var maxEd: Int?
        var kept: [String] = []
        for part in query.split(separator: "&", omittingEmptySubsequences: true) {
            let partStr = String(part)
            let key = partStr.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? partStr
            let value = partStr.contains("=") ? String(partStr[partStr.index(after: partStr.firstIndex(of: "=")!)...]) : ""
            if key.lowercased() == "ed" {
                if let n = Int(value.trimmingCharacters(in: .whitespaces)), n > 0 {
                    maxEd = min(max(n, 1), defaultMaxEarlyData)
                }
            } else {
                kept.append(partStr)
            }
        }
        let basePath = pathname.isEmpty ? "/" : pathname
        let path = kept.isEmpty ? basePath : basePath + "?" + kept.joined(separator: "&")
        if let maxEd = maxEd {
            return WsEndpoint(path: path, maxEarlyData: maxEd, earlyDataHeaderName: earlyDataHeaderName)
        }
        return WsEndpoint(path: path, maxEarlyData: nil, earlyDataHeaderName: nil)
    }

    /// WS 出站的 TLS ALPN：无论订阅里给的 alpn 是什么，都必须只留 HTTP/1.1
    static func wsAlpn(_ nodeAlpn: [String]) -> [String] { wsALPN }

    /// Stage-2 真·实测用的本地探测端口叠加层（在电已连接的隧道配置里临时加入 mixed 入站 + 候选出站）
    struct ProbeOverlay {
        let candidates: [String]
        let ports: [Int]
    }

    struct RouteOptions {
        var bypassLan: Bool = true
        var bypassChina: Bool = false
        var chinaCidrs: [String] = []
        var directDomains: [String] = []
        var proxyDomains: [String] = []
        var directCidrs: [String] = []
        var proxyCidrs: [String] = []
        var mtu: Int = 9000
        var preferIpv6: Bool = false
        var tunStack: String = "gvisor"
        var logLevel: String = "info"
        var remoteDnsMode: RemoteDnsMode = .googleDoh
        var useFakeIp: Bool = true
        /// FakeIP 缓存文件（store_fakeip）；macOS 上用绝对路径
        var cacheFilePath: String = fakeipCacheFile
    }

    // MARK: - 出站

    /// 构建代理出站（server 已是优选 IP，其余字段原样保留；TLS 开关按端口策略决定）
    static func buildProxyOutbound(_ node: CfNewNode, tlsOverride: Bool? = nil, tag: String = tagProxy) -> [String: Any] {
        var outbound: [String: Any] = [
            "type": node.proxyProtocol == .vless ? "vless" : "trojan",
            "tag": tag,
            "server": node.server,
            "server_port": node.port
        ]
        if node.proxyProtocol == .vless {
            outbound["uuid"] = node.uuid
            if !node.flow.isEmpty { outbound["flow"] = node.flow }
        } else {
            outbound["password"] = node.password
        }

        let tlsEnabled = tlsOverride ?? PortPolicy.tlsEnabled(for: node.port, nodeFallbackTls: node.tlsEnabled)
        if tlsEnabled {
            var tls: [String: Any] = [
                "enabled": true,
                "server_name": node.tlsServerName,
                "alpn": wsAlpn(node.alpn)
            ]
            if node.allowInsecure { tls["insecure"] = true }
            tls["utls"] = [
                "enabled": true,
                "fingerprint": node.fingerprint.isEmpty ? "chrome" : node.fingerprint
            ]
            outbound["tls"] = tls
        }

        let ws = parseWsEndpoint(node.path)
        var transport: [String: Any] = [
            "type": "ws",
            "path": ws.path,
            "headers": ["Host": node.wsHostHeader]
        ]
        if let maxEd = ws.maxEarlyData, maxEd > 0 {
            transport["max_early_data"] = maxEd
            transport["early_data_header_name"] = ws.earlyDataHeaderName ?? earlyDataHeaderName
        }
        outbound["transport"] = transport
        return outbound
    }

    static func buildRemoteDnsServer(_ mode: RemoteDnsMode) -> [String: Any] {
        var server: [String: Any] = ["tag": tagDNSRemote]
        switch mode {
        case .googleDoh:
            server["type"] = "https"
            server["server"] = remoteDnsServer
            server["path"] = remoteDnsPath
            server["tls"] = ["enabled": true, "server_name": remoteDnsServerName]
        case .googleDohDomain:
            server["type"] = "https"
            server["server"] = remoteDnsHost
            server["path"] = remoteDnsPath
            server["tls"] = ["enabled": true]
        case .googleTcp:
            server["type"] = "tcp"
            server["server"] = remoteDnsServer
        }
        server["detour"] = tagProxy
        return server
    }

    // MARK: - 完整 TUN 配置

    static func buildConfig(_ node: CfNewNode, options: RouteOptions = RouteOptions(), probe: ProbeOverlay? = nil) -> [String: Any] {
        var root: [String: Any] = [:]

        // ---- log ----
        root["log"] = ["level": options.logLevel, "timestamp": true]

        // ---- dns ----
        var dnsServers: [[String: Any]] = []
        if options.useFakeIp {
            dnsServers.append([
                "type": "fakeip",
                "tag": tagDNSFake,
                "inet4_range": fakeipInet4Range,
                "inet6_range": fakeipInet6Range
            ])
        }
        dnsServers.append([
            "type": "udp",
            "tag": tagDNSDirect,
            "server": directDnsServer
        ])
        dnsServers.append(buildRemoteDnsServer(options.remoteDnsMode))

        var dnsRules: [[String: Any]] = []
        if !options.directDomains.isEmpty {
            dnsRules.append(["domain_suffix": options.directDomains, "server": tagDNSDirect])
        }
        if options.useFakeIp {
            dnsRules.append([
                "inbound": [tagTunIn],
                "server": tagDNSFake,
                "disable_cache": true
            ])
        }
        var dns: [String: Any] = [
            "servers": dnsServers,
            "final": tagDNSRemote,
            "strategy": options.preferIpv6 ? "prefer_ipv6" : "prefer_ipv4"
        ]
        if !dnsRules.isEmpty { dns["rules"] = dnsRules }
        root["dns"] = dns

        if options.useFakeIp {
            root["experimental"] = [
                "cache_file": [
                    "enabled": true,
                    "path": options.cacheFilePath,
                    "store_fakeip": true
                ]
            ]
        }

        // ---- inbounds: TUN (+ 可选本地探测 mixed 入站) ----
        var inbounds: [[String: Any]] = [[
            "type": "tun",
            "tag": tagTunIn,
            "address": [tunInet4Address, tunInet6Address],
            "mtu": options.mtu,
            "auto_route": true,
            "strict_route": false,
            "endpoint_independent_nat": true,
            "stack": TunStack.stackName(for: options.tunStack)
        ]]

        // ---- outbounds ----
        var outbounds: [[String: Any]] = [buildProxyOutbound(node)]
        outbounds.append(["type": "direct", "tag": tagDirect])

        var probeRules: [[String: Any]] = []
        if let probe = probe, !probe.candidates.isEmpty {
            for (i, ip) in probe.candidates.enumerated() where i < probe.ports.count {
                let inboundTag = "probe-in-\(i)"
                let outboundTag = "cand-\(i)"
                inbounds.append([
                    "type": "mixed",
                    "tag": inboundTag,
                    "listen": "127.0.0.1",
                    "listen_port": probe.ports[i]
                ])
                outbounds.append(buildProxyOutbound(node.withServer(ip), tag: outboundTag))
                probeRules.append(["inbound": [inboundTag], "outbound": outboundTag])
            }
        }
        root["inbounds"] = inbounds
        root["outbounds"] = outbounds

        // ---- route ----
        var rules: [[String: Any]] = []
        // 探测入站优先路由到各自候选出站（必须先于 sniff / hijack-dns 等规则）
        rules.append(contentsOf: probeRules)
        rules.append(["action": "sniff"])
        rules.append(["port": [53], "action": "hijack-dns"])
        rules.append(["protocol": "dns", "action": "hijack-dns"])
        if !options.proxyDomains.isEmpty {
            rules.append(["domain_suffix": options.proxyDomains, "network": "tcp", "outbound": tagProxy])
        }
        if !options.proxyCidrs.isEmpty {
            rules.append(["ip_cidr": options.proxyCidrs, "network": "tcp", "outbound": tagProxy])
        }
        if options.bypassLan {
            rules.append(["ip_is_private": true, "outbound": tagDirect])
        }
        if !options.directDomains.isEmpty {
            rules.append(["domain_suffix": options.directDomains, "outbound": tagDirect])
        }
        if options.bypassChina && !options.chinaCidrs.isEmpty {
            rules.append(["ip_cidr": options.chinaCidrs, "outbound": tagDirect])
        }
        if !options.directCidrs.isEmpty {
            rules.append(["ip_cidr": options.directCidrs, "outbound": tagDirect])
        }
        // 兜底：byjoey/cfnew 的 Worker 只承载 TCP + DNS 53，其它 UDP 包会打断整条 WS 连接
        rules.append(["network": "udp", "action": "reject"])

        root["route"] = [
            "auto_detect_interface": true,
            "final": tagProxy,
            "rules": rules,
            "default_domain_resolver": ["server": tagDNSDirect]
        ]
        return root
    }

    static func buildConfigJSON(_ node: CfNewNode, options: RouteOptions = RouteOptions(), probe: ProbeOverlay? = nil) -> String {
        jsonString(buildConfig(node, options: options, probe: probe))
    }

    // MARK: - 系统代理模式配置（macOS 默认：无 TUN，仅本机 127.0.0.1 mixed 入站）

    /// macOS 默认「系统代理」模式：sing-box 子进程只监听本机 mixed 入站（HTTP CONNECT + SOCKS5），
    /// 由系统代理把浏览器 / App 的流量导进来，不需要 root 权限或网络扩展。
    static func buildSystemProxyConfig(
        _ node: CfNewNode,
        options: RouteOptions = RouteOptions(),
        mixedPort: Int = SystemProxyDefaults.mixedPort
    ) -> [String: Any] {
        var root: [String: Any] = [:]
        root["log"] = ["level": options.logLevel, "timestamp": true]

        // ---- dns（仅用于直连规则命中时的本地域名解析；代理出站把域名原样交给 Worker 解析）----
        var dnsServers: [[String: Any]] = [[
            "type": "udp",
            "tag": tagDNSDirect,
            "server": directDnsServer
        ]]
        dnsServers.append(buildRemoteDnsServer(options.remoteDnsMode))
        var dns: [String: Any] = [
            "servers": dnsServers,
            "final": tagDNSRemote,
            "strategy": options.preferIpv6 ? "prefer_ipv6" : "prefer_ipv4"
        ]
        if !options.directDomains.isEmpty {
            dns["rules"] = [["domain_suffix": options.directDomains, "server": tagDNSDirect]]
        }
        root["dns"] = dns

        // ---- inbounds：本机 mixed（HTTP + SOCKS5）----
        root["inbounds"] = [[
            "type": "mixed",
            "tag": tagMixedIn,
            "listen": SystemProxyDefaults.listenHost,
            "listen_port": mixedPort
        ]]

        // ---- outbounds ----
        var outbounds: [[String: Any]] = [buildProxyOutbound(node)]
        outbounds.append(["type": "direct", "tag": tagDirect])
        root["outbounds"] = outbounds

        // ---- route ----
        var rules: [[String: Any]] = []
        rules.append(["action": "sniff"])
        if !options.proxyDomains.isEmpty {
            rules.append(["domain_suffix": options.proxyDomains, "network": "tcp", "outbound": tagProxy])
        }
        if !options.proxyCidrs.isEmpty {
            rules.append(["ip_cidr": options.proxyCidrs, "network": "tcp", "outbound": tagProxy])
        }
        if options.bypassLan {
            rules.append(["ip_is_private": true, "outbound": tagDirect])
        }
        if !options.directDomains.isEmpty {
            rules.append(["domain_suffix": options.directDomains, "outbound": tagDirect])
        }
        if options.bypassChina && !options.chinaCidrs.isEmpty {
            rules.append(["ip_cidr": options.chinaCidrs, "outbound": tagDirect])
        }
        if !options.directCidrs.isEmpty {
            rules.append(["ip_cidr": options.directCidrs, "outbound": tagDirect])
        }
        // 兜底：Worker 只承载 TCP + DNS 53，其它 UDP 会打断整条 WS 连接
        rules.append(["network": "udp", "action": "reject"])

        root["route"] = [
            "auto_detect_interface": true,
            "final": tagProxy,
            "rules": rules,
            "default_domain_resolver": ["server": tagDNSDirect]
        ]
        return root
    }

    static func systemProxyConfigJSON(
        _ node: CfNewNode,
        options: RouteOptions = RouteOptions(),
        mixedPort: Int = SystemProxyDefaults.mixedPort
    ) -> String {
        jsonString(buildSystemProxyConfig(node, options: options, mixedPort: mixedPort))
    }

    /// 独立探测配置（无 TUN，仅 localhost mixed 入站 → 各候选出站），用于临时 headless sing-box 探测进程。
    /// `auto_detect_interface: true`：TUN 模式开启时让探测进程的出站绑定物理网卡，避免被主 TUN 接管成回环。
    static func buildStandaloneProbeConfig(_ node: CfNewNode, probe: ProbeOverlay) -> [String: Any] {
        var inbounds: [[String: Any]] = []
        var outbounds: [[String: Any]] = []
        var rules: [[String: Any]] = []
        for (i, ip) in probe.candidates.enumerated() where i < probe.ports.count {
            let inboundTag = "probe-in-\(i)"
            let outboundTag = "cand-\(i)"
            inbounds.append([
                "type": "mixed",
                "tag": inboundTag,
                "listen": "127.0.0.1",
                "listen_port": probe.ports[i]
            ])
            outbounds.append(buildProxyOutbound(node.withServer(ip), tag: outboundTag))
            rules.append(["inbound": [inboundTag], "outbound": outboundTag])
        }
        outbounds.append(["type": "direct", "tag": tagDirect])
        return [
            "log": ["level": "warn", "timestamp": false],
            "inbounds": inbounds,
            "outbounds": outbounds,
            "route": [
                "auto_detect_interface": true,
                "final": tagDirect,
                "rules": rules
            ]
        ]
    }

    static func jsonString(_ obj: Any) -> String {
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    // MARK: - 脱敏 / 摘要

    static let redacted = "••••（已隐藏）"

    /// 返回「完整但已脱敏」的 sing-box 配置 JSON（uuid / password 替换成占位符）
    static func redactConfigJSON(_ configJSON: String) -> String {
        guard let data = configJSON.data(using: .utf8),
              var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return "（无法解析配置）"
        }
        if var outbounds = root["outbounds"] as? [[String: Any]] {
            for i in outbounds.indices {
                if outbounds[i]["uuid"] != nil { outbounds[i]["uuid"] = redacted }
                if outbounds[i]["password"] != nil { outbounds[i]["password"] = redacted }
            }
            root["outbounds"] = outbounds
        }
        return jsonString(root)
    }

    /// 生成「当前生效配置摘要」（UUID / password 全部隐藏）
    static func summarizeRedacted(_ configJSON: String) -> String {
        guard let data = configJSON.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return "无法解析当前配置"
        }
        var lines: [String] = []
        if let log = root["log"] as? [String: Any] {
            lines.append("log: level=\(log["level"] ?? "?")")
        }
        if let outbounds = root["outbounds"] as? [[String: Any]] {
            for ob in outbounds {
                let type = ob["type"] as? String ?? ""
                let tag = ob["tag"] as? String ?? ""
                var line = "outbound[\(tag)] type=\(type)"
                if let server = ob["server"] as? String {
                    line += " server=\(server):\(ob["server_port"] ?? 0)"
                }
                if let tls = ob["tls"] as? [String: Any] {
                    line += " | TLS=on sni=\(tls["server_name"] ?? "")"
                    if let alpn = tls["alpn"] as? [String] {
                        line += " alpn=[\(alpn.joined(separator: ","))]"
                    }
                    if let utls = tls["utls"] as? [String: Any] {
                        line += " utls=\(utls["fingerprint"] ?? "")"
                    }
                }
                if let tr = ob["transport"] as? [String: Any] {
                    line += " | transport=\(tr["type"] ?? "")"
                    line += " path=\(tr["path"] ?? "/")"
                    if let maxEd = tr["max_early_data"] {
                        line += " max_early_data=\(maxEd)"
                        line += " early_data_header=\(tr["early_data_header_name"] ?? "")"
                    }
                    if let headers = tr["headers"] as? [String: Any] {
                        line += " host=\(headers["Host"] ?? headers["host"] ?? "")"
                    }
                }
                if type == "vless", ob["uuid"] != nil { line += " | uuid=\(redacted)" }
                if ob["password"] != nil { line += " | password=\(redacted)" }
                lines.append(line)
            }
        }
        if let dns = root["dns"] as? [String: Any] {
            lines.append("dns: final=\(dns["final"] ?? "") strategy=\(dns["strategy"] ?? "")")
            if let servers = dns["servers"] as? [[String: Any]] {
                for s in servers {
                    var line = "  server[\(s["tag"] ?? "")] type=\(s["type"] ?? "")"
                    if let server = s["server"] { line += " server=\(server)" }
                    if let path = s["path"] { line += " path=\(path)" }
                    if let detour = s["detour"] { line += " detour=\(detour)" }
                    lines.append(line)
                }
            }
        }
        if let inbounds = root["inbounds"] as? [[String: Any]] {
            for tun in inbounds where (tun["type"] as? String) == "tun" {
                lines.append("tun: stack=\(tun["stack"] ?? "") mtu=\(tun["mtu"] ?? 0) auto_route=\(tun["auto_route"] ?? false) strict_route=\(tun["strict_route"] ?? false) endpoint_independent_nat=\(tun["endpoint_independent_nat"] ?? false)")
            }
        }
        if let route = root["route"] as? [String: Any] {
            lines.append("route: final=\(route["final"] ?? "") auto_detect_interface=\(route["auto_detect_interface"] ?? false)")
            if let rules = route["rules"] as? [[String: Any]] {
                for (i, r) in rules.enumerated() {
                    var parts: [String] = []
                    if let ds = r["domain_suffix"] as? [Any] { parts.append("domain_suffix(\(ds.count))") }
                    if let cidr = r["ip_cidr"] as? [Any] { parts.append("ip_cidr(\(cidr.count))") }
                    if r["ip_is_private"] != nil { parts.append("ip_is_private") }
                    if let p = r["protocol"] { parts.append("protocol=\(p)") }
                    if r["network"] != nil { parts.append("network=\(r["network"] ?? "")") }
                    if r["port"] != nil { parts.append("port=\(r["port"] ?? "")") }
                    if let a = r["action"] { parts.append("action=\(a)") }
                    if let o = r["outbound"] { parts.append("→ \(o)") }
                    if let inbound = r["inbound"] as? [Any] { parts.append("inbound(\(inbound.count))") }
                    lines.append("  rule[\(i)]: \(parts.joined(separator: " "))")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
