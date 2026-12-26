import Foundation

/// v1.0.13：收藏的优选 IP（收藏时记录当时的网络环境 / 运营商 / 测速服务与指标快照）。
struct FavoriteIpRecord: Codable, Equatable, Identifiable {
    var id: String = UUID().uuidString
    var ip: String
    var port: Int = 443
    var regionCode: String = ""
    var countryCode: String = ""
    var avgLatencyMs: Double = 0.0
    var downloadSpeedMBps: Double = 0.0
    var packetLoss: Double = 0.0
    var score: Int = 0
    /// 如 "Google" / "X" / "CF 直连"
    var probeTargetName: String = FavoriteIpRecord.probeTargetCF
    /// WiFi / 移动数据 / 以太网 / 其他
    var networkType: String = FavoriteIpRecord.networkOther
    /// 如 "中国电信"；读不到为 ""
    var carrierName: String = ""
    /// 用户可选备注
    var note: String = ""
    var savedAtEpochMs: TimeInterval = Date().timeIntervalSince1970 * 1000.0

    enum CodingKeys: String, CodingKey {
        case id, ip, port, regionCode, countryCode, avgLatencyMs, downloadSpeedMBps
        case packetLoss, score, probeTargetName, networkType, carrierName, note, savedAtEpochMs
    }

    init(ip: String, port: Int = 443) {
        self.ip = ip
        self.port = port
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawId = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        id = rawId.isEmpty ? UUID().uuidString : rawId
        ip = try c.decodeIfPresent(String.self, forKey: .ip) ?? ""
        let p = try c.decodeIfPresent(Int.self, forKey: .port) ?? 443
        port = (1...65535).contains(p) ? p : 443
        regionCode = try c.decodeIfPresent(String.self, forKey: .regionCode) ?? ""
        countryCode = try c.decodeIfPresent(String.self, forKey: .countryCode) ?? ""
        avgLatencyMs = try c.decodeIfPresent(Double.self, forKey: .avgLatencyMs) ?? 0
        downloadSpeedMBps = try c.decodeIfPresent(Double.self, forKey: .downloadSpeedMBps) ?? 0
        packetLoss = try c.decodeIfPresent(Double.self, forKey: .packetLoss) ?? 0
        score = try c.decodeIfPresent(Int.self, forKey: .score) ?? 0
        let target = try c.decodeIfPresent(String.self, forKey: .probeTargetName) ?? ""
        probeTargetName = target.isEmpty ? FavoriteIpRecord.probeTargetCF : target
        networkType = FavoriteIpRecord.normalizeNetworkType(try c.decodeIfPresent(String.self, forKey: .networkType))
        var carrier = try c.decodeIfPresent(String.self, forKey: .carrierName) ?? ""
        carrier = carrier.trimmingCharacters(in: .whitespacesAndNewlines)
        if carrier.lowercased() == "null" { carrier = "" }
        carrierName = carrier
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        savedAtEpochMs = try c.decodeIfPresent(TimeInterval.self, forKey: .savedAtEpochMs) ?? Date().timeIntervalSince1970 * 1000.0
    }

    /// 网络环境标签：如 "中国电信 · 移动数据"（无运营商时只有 "移动数据" / "WiFi"）
    var envLabel: String {
        let net = networkType.trimmingCharacters(in: .whitespaces).isEmpty ? FavoriteIpRecord.networkOther : networkType.trimmingCharacters(in: .whitespaces)
        let carrier = carrierName.trimmingCharacters(in: .whitespaces)
        return carrier.isEmpty ? net : "\(carrier) · \(net)"
    }

    /// 是否 CF 直连结果（非 Stage-2 真·实测）
    var isCfDirect: Bool {
        probeTargetName.isEmpty || probeTargetName.uppercased().hasPrefix("CF")
    }

    /// 界面上展示的测速标签：如 "Google 实测" / "X 实测" / "CF 直连"
    var probeLabel: String {
        isCfDirect ? FavoriteIpRecord.probeTargetCF : "\(probeTargetName) 实测"
    }

    /// 国家/地区代码（优先已存 countryCode，缺失时按 colo 反查）
    var resolvedCountryCode: String {
        let code = countryCode.trimmingCharacters(in: .whitespaces)
        return code.isEmpty ? ColoCountryMapper.info(for: regionCode).countryCode : code
    }

    var countryFlag: String {
        ColoCountryMapper.flagEmoji(for: resolvedCountryCode)
    }

    var countryName: String {
        let info = ColoCountryMapper.info(for: regionCode)
        if info.countryCode == "ZZ" && resolvedCountryCode != "ZZ" {
            return ColoCountryMapper.selectableCountries.first(where: { $0.code == resolvedCountryCode })?.name ?? info.countryName
        }
        return info.countryName
    }

    /// 如 "🇭🇰 中国香港 · HKG"
    var regionDisplayLabel: String {
        let code = regionCode.trimmingCharacters(in: .whitespaces).isEmpty ? "N/A" : regionCode.uppercased()
        return "\(countryFlag) \(countryName) · \(code)"
    }

    /// 收藏时的目标服务（CF 直连 → nil）
    var probeTarget: ProbeTarget? {
        isCfDirect ? nil : ProbeTarget.fromDisplayName(probeTargetName)
    }

    var formattedTime: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: Date(timeIntervalSince1970: savedAtEpochMs / 1000.0))
    }

    /// 还原成 SpeedTestResult（用于「一键使用」后作为当前生效结果 / 记入切换历史）
    func toSpeedTestResult() -> SpeedTestResult {
        let target = probeTarget
        let sent = 3
        let received: Int
        if packetLoss <= 0 {
            received = sent
        } else {
            received = min(sent, max(0, Int((Double(sent) * (1.0 - packetLoss / 100.0)).rounded())))
        }
        return SpeedTestResult(
            id: id,
            ipAddress: ip,
            packetsSent: sent,
            packetsReceived: received,
            packetLoss: packetLoss,
            avgLatency: avgLatencyMs,
            downloadSpeed: downloadSpeedMBps,
            regionCode: regionCode,
            testTime: savedAtEpochMs,
            realLatencyMs: target != nil ? avgLatencyMs : nil,
            realSpeedMBps: target != nil ? downloadSpeedMBps : nil,
            probeMode: target?.id ?? ""
        )
    }

    static let probeTargetCF = "CF 直连"
    static let networkWiFi = "WiFi"
    static let networkCellular = "移动数据"
    static let networkEthernet = "以太网"
    static let networkOther = "其他"

    /// 把任意网络标签归一成 4 档：WiFi / 移动数据 / 以太网 / 其他
    static func normalizeNetworkType(_ label: String?) -> String {
        let raw = (label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return networkOther }
        let upper = raw.uppercased()
        if upper == "WIFI" { return networkWiFi }
        if raw.contains("移动") || raw.contains("蜂窝") || upper == "CELLULAR" { return networkCellular }
        if raw.contains("以太") || upper == "ETHERNET" { return networkEthernet }
        return networkOther
    }

    static func decodeList(from data: Data?) -> [FavoriteIpRecord] {
        guard let data = data, !data.isEmpty else { return [] }
        let decoder = JSONDecoder()
        guard let list = try? decoder.decode([FavoriteIpRecord].self, from: data) else { return [] }
        return list.filter { !$0.ip.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    static func encodeList(_ list: [FavoriteIpRecord]) -> Data? {
        try? JSONEncoder().encode(list)
    }
}

/// 收藏列表纯逻辑（添加 / 取消 / 按 (ip, port) 去重）
enum FavoriteListOps {
    static func contains(_ list: [FavoriteIpRecord], ip: String, port: Int) -> Bool {
        list.contains(where: { $0.ip == ip && $0.port == port })
    }

    /// 添加（或替换同 (ip, port) 的旧收藏）；最新的放最前
    static func add(_ list: [FavoriteIpRecord], _ record: FavoriteIpRecord) -> [FavoriteIpRecord] {
        [record] + list.filter { !($0.ip == record.ip && $0.port == record.port) }
    }

    static func remove(_ list: [FavoriteIpRecord], id: String) -> [FavoriteIpRecord] {
        list.filter { $0.id != id }
    }
}
