import Foundation

/// 兼容 iOS 16 / Swift 5.9 的无符号 128 位整数（用于 IPv6 CIDR 计算）
struct IPv6UInt128: Equatable, Comparable {
    var high: UInt64
    var low: UInt64

    static let zero = IPv6UInt128(high: 0, low: 0)
    static let max = IPv6UInt128(high: UInt64.max, low: UInt64.max)

    static func < (lhs: IPv6UInt128, rhs: IPv6UInt128) -> Bool {
        if lhs.high != rhs.high { return lhs.high < rhs.high }
        return lhs.low < rhs.low
    }

    static func adding(_ a: IPv6UInt128, _ b: IPv6UInt128) -> IPv6UInt128 {
        let (lowSum, overflow) = a.low.addingReportingOverflow(b.low)
        let highSum = a.high &+ b.high &+ (overflow ? 1 : 0)
        return IPv6UInt128(high: highSum, low: lowSum)
    }

    static func subtracting(_ a: IPv6UInt128, _ b: IPv6UInt128) -> IPv6UInt128 {
        let (lowDiff, borrow) = a.low.subtractingReportingOverflow(b.low)
        let highDiff = a.high &- b.high &- (borrow ? 1 : 0)
        return IPv6UInt128(high: highDiff, low: lowDiff)
    }

    static func bitwiseAnd(_ a: IPv6UInt128, _ b: IPv6UInt128) -> IPv6UInt128 {
        IPv6UInt128(high: a.high & b.high, low: a.low & b.low)
    }

    static func bitwiseOr(_ a: IPv6UInt128, _ b: IPv6UInt128) -> IPv6UInt128 {
        IPv6UInt128(high: a.high | b.high, low: a.low | b.low)
    }

    static func prefixMask(_ prefixLength: Int) -> IPv6UInt128 {
        if prefixLength <= 0 { return .zero }
        if prefixLength >= 128 { return .max }
        if prefixLength < 64 {
            let highMask = UInt64.max << (64 - prefixLength)
            return IPv6UInt128(high: highMask, low: 0)
        } else if prefixLength == 64 {
            return IPv6UInt128(high: UInt64.max, low: 0)
        } else {
            let lowBits = prefixLength - 64
            let lowMask = UInt64.max << (64 - lowBits)
            return IPv6UInt128(high: UInt64.max, low: lowMask)
        }
    }

    static func hostMask(_ prefixLength: Int) -> IPv6UInt128 {
        let mask = prefixMask(prefixLength)
        return IPv6UInt128(high: ~mask.high, low: ~mask.low)
    }
}

/// IP 段解析和随机 IP 生成工具（支持 IPv4 / IPv6 CIDR）
enum IpRangeParser {
    struct IpRange: Equatable {
        let startIp: IPv6UInt128
        let endIp: IPv6UInt128
        let isIpv6: Bool
        let cidrText: String
    }

    /// 解析单个 CIDR 字符串（如 "173.245.48.0/20" 或 "2400:cb00:2049::/48"）
    static func parseCidr(_ cidr: String) -> IpRange? {
        let trimmed = cidr.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/").map(String.init)
        guard parts.count == 2,
              let prefixLength = Int(parts[1].trimmingCharacters(in: .whitespaces)) else {
            return nil
        }

        let ip = parts[0].trimmingCharacters(in: .whitespaces)
        if ip.contains(":") {
            guard (0...128).contains(prefixLength),
                  let expanded = expandIpv6(ip),
                  let ipVal = ipv6ToUInt128(expanded) else {
                return nil
            }
            let mask = IPv6UInt128.prefixMask(prefixLength)
            let hMask = IPv6UInt128.hostMask(prefixLength)
            let network = IPv6UInt128.bitwiseAnd(ipVal, mask)
            let broadcast = IPv6UInt128.bitwiseOr(network, hMask)

            if prefixLength == 128 {
                return IpRange(startIp: network, endIp: network, isIpv6: true, cidrText: trimmed)
            } else {
                let start = IPv6UInt128.adding(network, IPv6UInt128(high: 0, low: 1))
                let end = IPv6UInt128.subtracting(broadcast, IPv6UInt128(high: 0, low: 1))
                return IpRange(startIp: start, endIp: end, isIpv6: true, cidrText: trimmed)
            }
        } else {
            guard (0...32).contains(prefixLength),
                  let ipVal = ipToUInt32(ip) else {
                return nil
            }
            let mask: UInt32 = prefixLength == 0 ? 0 : (UInt32.max << (32 - prefixLength))
            let network = ipVal & mask
            let broadcast = network | ~mask

            if prefixLength >= 31 {
                return IpRange(
                    startIp: IPv6UInt128(high: 0, low: UInt64(network)),
                    endIp: IPv6UInt128(high: 0, low: UInt64(broadcast)),
                    isIpv6: false,
                    cidrText: trimmed
                )
            } else {
                return IpRange(
                    startIp: IPv6UInt128(high: 0, low: UInt64(network) + 1),
                    endIp: IPv6UInt128(high: 0, low: UInt64(broadcast) - 1),
                    isIpv6: false,
                    cidrText: trimmed
                )
            }
        }
    }

    /// 解析多行 CIDR 文本
    static func parseIpFile(_ content: String) -> [IpRange] {
        content
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .components(separatedBy: .newlines)
            .compactMap { line -> IpRange? in
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
                return parseCidr(trimmed)
            }
            .filter { $0.endIp >= $0.startIp }
    }

    /// 从单个 IP 范围随机取样一个 IP
    static func getRandomIp(from range: IpRange) -> String {
        if range.startIp == range.endIp {
            return range.isIpv6
                ? uint128ToIpv6(range.startIp)
                : uint32ToIp(UInt32(truncatingIfNeeded: range.startIp.low))
        }

        let diff = IPv6UInt128.subtracting(range.endIp, range.startIp)

        if range.isIpv6 {
            // 与 Android 版一致：IPv6 地址池极其庞大（如 /48），
            // 锁定前置网络段位，仅随机最后 16 位主机号 (0x0000 ~ 0xFFFF)，避免命中黑洞节点。
            let offset: UInt64
            if diff.high > 0 || diff.low > 0xFFFF {
                offset = UInt64.random(in: 0...0xFFFF)
            } else {
                offset = UInt64.random(in: 0...diff.low)
            }
            let sampled = IPv6UInt128.adding(range.startIp, IPv6UInt128(high: 0, low: offset))
            return uint128ToIpv6(sampled)
        } else {
            let offset = UInt64.random(in: 0...diff.low)
            let ipVal = range.startIp.low + offset
            return uint32ToIp(UInt32(truncatingIfNeeded: ipVal))
        }
    }

    /// 从多个 IP 范围中按范围大小加权随机抽取一个 IP
    static func getRandomIp(from ranges: [IpRange]) -> String? {
        guard !ranges.isEmpty else { return nil }
        if ranges.count == 1 {
            return getRandomIp(from: ranges[0])
        }

        // IPv6 范围可能极大，使用等权或 capped 权重避免溢出
        let isIpv6List = ranges.contains(where: { $0.isIpv6 })
        if isIpv6List {
            let picked = ranges.randomElement()!
            return getRandomIp(from: picked)
        }

        var weights: [UInt64] = []
        var totalWeight: UInt64 = 0
        for r in ranges {
            let size = (r.endIp.low >= r.startIp.low) ? (r.endIp.low - r.startIp.low + 1) : 1
            weights.append(size)
            let (sum, overflow) = totalWeight.addingReportingOverflow(size)
            totalWeight = overflow ? UInt64.max : sum
        }

        guard totalWeight > 0 else {
            return getRandomIp(from: ranges.randomElement()!)
        }

        var ticket = UInt64.random(in: 0..<totalWeight)
        for (idx, w) in weights.enumerated() {
            if ticket < w {
                return getRandomIp(from: ranges[idx])
            }
            ticket -= w
        }
        return getRandomIp(from: ranges.last!)
    }

    static func isIpv6Address(_ ip: String) -> Bool {
        ip.contains(":")
    }

    // MARK: - Private IPv4 helpers

    private static func ipToUInt32(_ ip: String) -> UInt32? {
        let parts = ip.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var result: UInt32 = 0
        for part in parts {
            guard let num = UInt32(part), num <= 255 else { return nil }
            result = (result << 8) | num
        }
        return result
    }

    private static func uint32ToIp(_ ip: UInt32) -> String {
        "\((ip >> 24) & 0xFF).\((ip >> 16) & 0xFF).\((ip >> 8) & 0xFF).\(ip & 0xFF)"
    }

    // MARK: - Private IPv6 helpers

    private static func expandIpv6(_ ipv6: String) -> String? {
        var clean = ipv6.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
        if let slashIdx = clean.firstIndex(of: "/") {
            clean = String(clean[..<slashIdx])
        }

        if clean.contains("::") {
            let pieces = clean.components(separatedBy: "::")
            guard pieces.count == 2 else { return nil }
            let left = pieces[0].isEmpty ? [] : pieces[0].split(separator: ":").map(String.init)
            let right = pieces[1].isEmpty ? [] : pieces[1].split(separator: ":").map(String.init)
            let missing = 8 - left.count - right.count
            guard missing >= 0 else { return nil }
            let middle = Array(repeating: "0000", count: missing)
            let all = (left + middle + right).map { padHex4($0) }
            guard all.count == 8 else { return nil }
            return all.joined(separator: ":")
        } else {
            let parts = clean.split(separator: ":").map(String.init)
            guard parts.count == 8 else { return nil }
            return parts.map { padHex4($0) }.joined(separator: ":")
        }
    }

    private static func padHex4(_ s: String) -> String {
        if s.count >= 4 { return s }
        return String(repeating: "0", count: 4 - s.count) + s
    }

    private static func ipv6ToUInt128(_ expanded: String) -> IPv6UInt128? {
        let parts = expanded.split(separator: ":").map(String.init)
        guard parts.count == 8 else { return nil }
        var high: UInt64 = 0
        var low: UInt64 = 0
        for i in 0..<4 {
            guard let val = UInt64(parts[i], radix: 16) else { return nil }
            high = (high << 16) | val
        }
        for i in 4..<8 {
            guard let val = UInt64(parts[i], radix: 16) else { return nil }
            low = (low << 16) | val
        }
        return IPv6UInt128(high: high, low: low)
    }

    private static func uint128ToIpv6(_ value: IPv6UInt128) -> String {
        var words: [UInt16] = Array(repeating: 0, count: 8)
        for i in 0..<4 {
            let shift = (3 - i) * 16
            words[i] = UInt16((value.high >> shift) & 0xFFFF)
        }
        for i in 0..<4 {
            let shift = (3 - i) * 16
            words[i + 4] = UInt16((value.low >> shift) & 0xFFFF)
        }
        let hexParts = words.map { String($0, radix: 16) }
        return compressIpv6(hexParts)
    }

    private static func compressIpv6(_ parts: [String]) -> String {
        var bestStart = -1
        var bestLen = 0
        var curStart = -1
        var curLen = 0

        for i in 0..<parts.count {
            if parts[i] == "0" {
                if curStart == -1 {
                    curStart = i
                    curLen = 1
                } else {
                    curLen += 1
                }
            } else {
                if curLen > bestLen {
                    bestStart = curStart
                    bestLen = curLen
                }
                curStart = -1
                curLen = 0
            }
        }
        if curLen > bestLen {
            bestStart = curStart
            bestLen = curLen
        }

        if bestLen < 2 {
            return parts.joined(separator: ":")
        }

        let left = parts[0..<bestStart].joined(separator: ":")
        let right = parts[(bestStart + bestLen)..<parts.count].joined(separator: ":")
        return "\(left)::\(right)"
    }
}
