import Foundation

/// 测速结果数据模型
struct SpeedTestResult: Identifiable, Codable, Equatable, Comparable {
    var id: UUID = UUID()
    let ipAddress: String
    let packetsSent: Int
    let packetsReceived: Int
    let packetLoss: Double      // 丢包率 (0.00 - 100.00)
    let avgLatency: Double      // 平均延迟 (ms)
    let downloadSpeed: Double   // 下载速度 (MB/s)
    let regionCode: String      // Cloudflare Colo 三字码 (如 HKG / SJC / NRT)
    let testTime: TimeInterval  // Unix 时间戳 (秒)

    init(
        id: UUID = UUID(),
        ipAddress: String,
        packetsSent: Int,
        packetsReceived: Int,
        packetLoss: Double,
        avgLatency: Double,
        downloadSpeed: Double,
        regionCode: String,
        testTime: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.ipAddress = ipAddress
        self.packetsSent = packetsSent
        self.packetsReceived = packetsReceived
        self.packetLoss = packetLoss
        self.avgLatency = avgLatency
        self.downloadSpeed = downloadSpeed
        self.regionCode = regionCode
        self.testTime = testTime
    }

    /// 国家/地区信息（由 Colo 代码映射）
    var countryInfo: ColoCountryInfo {
        ColoCountryMapper.info(for: regionCode)
    }

    /// 国家/地区代码（ISO 3166-1 alpha-2，如 HK / SG / JP / US）
    var countryCode: String {
        countryInfo.countryCode
    }

    /// 国旗 Emoji（如 🇭🇰 / 🇸🇬 / 🇯🇵 / 🇺🇸）
    var countryFlag: String {
        countryInfo.flag
    }

    /// 国家/地区中文名称
    var countryName: String {
        countryInfo.countryName
    }

    /// 完整显示标签，例如 "🇭🇰 HKG"
    var regionDisplayLabel: String {
        let code = regionCode.isEmpty ? "N/A" : regionCode.uppercased()
        return "\(countryFlag) \(code)"
    }

    /// 排序规则：先按丢包率升序，再按延迟升序，最后按下载速度降序
    static func < (lhs: SpeedTestResult, rhs: SpeedTestResult) -> Bool {
        if lhs.packetLoss != rhs.packetLoss {
            return lhs.packetLoss < rhs.packetLoss
        }
        if lhs.avgLatency != rhs.avgLatency {
            return lhs.avgLatency < rhs.avgLatency
        }
        return lhs.downloadSpeed > rhs.downloadSpeed
    }

    var testTimeFormatted: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date(timeIntervalSince1970: testTime))
    }

    func toCsvString() -> String {
        let lossStr = String(format: "%.2f", packetLoss)
        let latencyStr = String(format: "%.2f", avgLatency)
        let speedStr = String(format: "%.2f", downloadSpeed)
        return "\(ipAddress),\(packetsSent),\(packetsReceived),\(lossStr),\(latencyStr),\(speedStr),\(regionCode),\(countryCode),\(countryFlag) \(countryName),\(testTimeFormatted)"
    }

    static var csvHeader: String {
        "IP 地址,已发送,已接收,丢包率,平均延迟(ms),下载速度(MB/s),机房代码,国家代码,国家/地区,测试时间"
    }
}
