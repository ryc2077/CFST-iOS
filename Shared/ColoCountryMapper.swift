import Foundation

/// Cloudflare Colo 机房对应的国家/地区信息
struct ColoCountryInfo: Hashable, Identifiable {
    let countryCode: String   // ISO 3166-1 alpha-2, 如 "HK", "SG", "JP", "US"，未知为 "ZZ"
    let countryName: String   // 中文显示名
    let cityName: String      // 城市名（可选）

    var id: String { countryCode }

    /// 根据 ISO 3166-1 alpha-2 代码动态生成国旗 Emoji
    var flag: String {
        ColoCountryMapper.flagEmoji(for: countryCode)
    }

    /// 下拉菜单/筛选器标签，例如 "🇭🇰 中国香港"
    var displayLabel: String {
        "\(flag) \(countryName)"
    }
}

/// 国家筛选选项（包含“不限国家”）
struct CountryFilterOption: Identifiable, Hashable {
    static let anyCode = ""   // 空字符串表示不限国家

    let code: String          // "" 表示不限国家，其余为 ISO alpha-2
    let name: String
    let flag: String

    var id: String { code }

    var displayLabel: String {
        "\(flag) \(name)"
    }

    static let any = CountryFilterOption(
        code: anyCode,
        name: "不限国家",
        flag: "🌐"
    )
}

/// Cloudflare 机房 IATA 三字码 -> 国家/地区映射表
enum ColoCountryMapper {
    /// “不限国家”选项常量
    static let anyCountryCode = CountryFilterOption.anyCode

    static let unknownInfo = ColoCountryInfo(
        countryCode: "ZZ",
        countryName: "未知地区",
        cityName: "未知"
    )

    /// 将 ISO 3166-1 alpha-2 代码转换为国旗 Emoji
    static func flagEmoji(for isoCountryCode: String) -> String {
        let code = isoCountryCode.uppercased()
        guard code.count == 2,
              code != "ZZ",
              code.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return "🌐"
        }
        let base: UInt32 = 127397
        var scalars = String.UnicodeScalarView()
        for scalar in code.unicodeScalars {
            guard let regional = UnicodeScalar(base + scalar.value) else {
                return "🌐"
            }
            scalars.append(regional)
        }
        return String(scalars)
    }

    /// 查询 Colo 对应的国家信息
    static func info(for colo: String) -> ColoCountryInfo {
        let key = colo.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !key.isEmpty, key != "N/A" else {
            return unknownInfo
        }
        if let hit = coloMap[key] {
            return hit
        }
        return unknownInfo
    }

    /// 判断某个 Colo 是否匹配目标国家筛选（空字符串 = 不限国家）
    static func matches(colo: String, targetCountryCode: String) -> Bool {
        let target = targetCountryCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if target.isEmpty {
            return true
        }
        return info(for: colo).countryCode.uppercased() == target
    }

    /// 常见可筛选国家/地区列表（首项固定为“不限国家”）
    static let selectableCountries: [CountryFilterOption] = {
        let ordered: [(String, String)] = [
            ("HK", "中国香港"),
            ("SG", "新加坡"),
            ("JP", "日本"),
            ("TW", "中国台湾"),
            ("KR", "韩国"),
            ("US", "美国"),
            ("GB", "英国"),
            ("DE", "德国"),
            ("NL", "荷兰"),
            ("FR", "法国"),
            ("CA", "加拿大"),
            ("AU", "澳大利亚"),
            ("MY", "马来西亚"),
            ("TH", "泰国"),
            ("VN", "越南"),
            ("PH", "菲律宾"),
            ("ID", "印度尼西亚"),
            ("IN", "印度"),
            ("CN", "中国大陆"),
            ("MO", "中国澳门"),
            ("RU", "俄罗斯"),
            ("SE", "瑞典"),
            ("CH", "瑞士"),
            ("IT", "意大利"),
            ("ES", "西班牙"),
            ("PL", "波兰"),
            ("FI", "芬兰"),
            ("NO", "挪威"),
            ("DK", "丹麦"),
            ("IE", "爱尔兰"),
            ("AT", "奥地利"),
            ("BE", "比利时"),
            ("BR", "巴西"),
            ("MX", "墨西哥"),
            ("AR", "阿根廷"),
            ("CL", "智利"),
            ("AE", "阿联酋"),
            ("TR", "土耳其"),
            ("IL", "以色列"),
            ("ZA", "南非"),
            ("NZ", "新西兰"),
            ("UA", "乌克兰")
        ]
        var list = [CountryFilterOption.any]
        for (code, name) in ordered {
            list.append(CountryFilterOption(code: code, name: name, flag: flagEmoji(for: code)))
        }
        return list
    }()

    /// 根据国家代码获取友好名称
    static func countryName(for code: String) -> String {
        let upper = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper.isEmpty { return "不限国家" }
        if let found = selectableCountries.first(where: { $0.code == upper }) {
            return found.name
        }
        if let found = coloMap.values.first(where: { $0.countryCode == upper }) {
            return found.countryName
        }
        return upper == "ZZ" ? "未知地区" : upper
    }

    /// Cloudflare 常见 IATA Colo -> (ISO国家码, 中文国家名, 城市)
    static let coloMap: [String: ColoCountryInfo] = [
        // 大中华区
        "HKG": .init(countryCode: "HK", countryName: "中国香港", cityName: "香港"),
        "MFM": .init(countryCode: "MO", countryName: "中国澳门", cityName: "澳门"),
        "TPE": .init(countryCode: "TW", countryName: "中国台湾", cityName: "台北"),
        "KHH": .init(countryCode: "TW", countryName: "中国台湾", cityName: "高雄"),
        "PEK": .init(countryCode: "CN", countryName: "中国大陆", cityName: "北京"),
        "PVG": .init(countryCode: "CN", countryName: "中国大陆", cityName: "上海"),
        "SHA": .init(countryCode: "CN", countryName: "中国大陆", cityName: "上海"),
        "CAN": .init(countryCode: "CN", countryName: "中国大陆", cityName: "广州"),
        "SZX": .init(countryCode: "CN", countryName: "中国大陆", cityName: "深圳"),
        "CTU": .init(countryCode: "CN", countryName: "中国大陆", cityName: "成都"),
        "CKG": .init(countryCode: "CN", countryName: "中国大陆", cityName: "重庆"),
        "HGH": .init(countryCode: "CN", countryName: "中国大陆", cityName: "杭州"),
        "NKG": .init(countryCode: "CN", countryName: "中国大陆", cityName: "南京"),
        "WUH": .init(countryCode: "CN", countryName: "中国大陆", cityName: "武汉"),
        "XIY": .init(countryCode: "CN", countryName: "中国大陆", cityName: "西安"),
        "TSN": .init(countryCode: "CN", countryName: "中国大陆", cityName: "天津"),
        "TAO": .init(countryCode: "CN", countryName: "中国大陆", cityName: "青岛"),
        "DLC": .init(countryCode: "CN", countryName: "中国大陆", cityName: "大连"),
        "CSX": .init(countryCode: "CN", countryName: "中国大陆", cityName: "长沙"),
        "XMN": .init(countryCode: "CN", countryName: "中国大陆", cityName: "厦门"),
        "FOC": .init(countryCode: "CN", countryName: "中国大陆", cityName: "福州"),
        "SHE": .init(countryCode: "CN", countryName: "中国大陆", cityName: "沈阳"),
        "CGO": .init(countryCode: "CN", countryName: "中国大陆", cityName: "郑州"),
        "KMG": .init(countryCode: "CN", countryName: "中国大陆", cityName: "昆明"),
        "TNA": .init(countryCode: "CN", countryName: "中国大陆", cityName: "济南"),
        "HFE": .init(countryCode: "CN", countryName: "中国大陆", cityName: "合肥"),
        "NNG": .init(countryCode: "CN", countryName: "中国大陆", cityName: "南宁"),
        "KWE": .init(countryCode: "CN", countryName: "中国大陆", cityName: "贵阳"),
        "TYN": .init(countryCode: "CN", countryName: "中国大陆", cityName: "太原"),
        "HRB": .init(countryCode: "CN", countryName: "中国大陆", cityName: "哈尔滨"),
        "SJW": .init(countryCode: "CN", countryName: "中国大陆", cityName: "石家庄"),
        "HAK": .init(countryCode: "CN", countryName: "中国大陆", cityName: "海口"),
        "LHW": .init(countryCode: "CN", countryName: "中国大陆", cityName: "兰州"),
        "KHN": .init(countryCode: "CN", countryName: "中国大陆", cityName: "南昌"),
        "CGQ": .init(countryCode: "CN", countryName: "中国大陆", cityName: "长春"),
        "WUX": .init(countryCode: "CN", countryName: "中国大陆", cityName: "无锡"),
        "SZV": .init(countryCode: "CN", countryName: "中国大陆", cityName: "苏州"),
        "ZUH": .init(countryCode: "CN", countryName: "中国大陆", cityName: "珠海"),

        // 东亚 / 东南亚
        "SIN": .init(countryCode: "SG", countryName: "新加坡", cityName: "新加坡"),
        "NRT": .init(countryCode: "JP", countryName: "日本", cityName: "东京"),
        "HND": .init(countryCode: "JP", countryName: "日本", cityName: "东京"),
        "KIX": .init(countryCode: "JP", countryName: "日本", cityName: "大阪"),
        "FUK": .init(countryCode: "JP", countryName: "日本", cityName: "福冈"),
        "OKA": .init(countryCode: "JP", countryName: "日本", cityName: "冲绳"),
        "ICN": .init(countryCode: "KR", countryName: "韩国", cityName: "首尔"),
        "GMP": .init(countryCode: "KR", countryName: "韩国", cityName: "首尔"),
        "PUS": .init(countryCode: "KR", countryName: "韩国", cityName: "釜山"),
        "KUL": .init(countryCode: "MY", countryName: "马来西亚", cityName: "吉隆坡"),
        "JHB": .init(countryCode: "MY", countryName: "马来西亚", cityName: "新山"),
        "PEN": .init(countryCode: "MY", countryName: "马来西亚", cityName: "槟城"),
        "KCH": .init(countryCode: "MY", countryName: "马来西亚", cityName: "古晋"),
        "BKK": .init(countryCode: "TH", countryName: "泰国", cityName: "曼谷"),
        "CNX": .init(countryCode: "TH", countryName: "泰国", cityName: "清迈"),
        "HAN": .init(countryCode: "VN", countryName: "越南", cityName: "河内"),
        "SGN": .init(countryCode: "VN", countryName: "越南", cityName: "胡志明市"),
        "DAD": .init(countryCode: "VN", countryName: "越南", cityName: "岘港"),
        "MNL": .init(countryCode: "PH", countryName: "菲律宾", cityName: "马尼拉"),
        "CEB": .init(countryCode: "PH", countryName: "菲律宾", cityName: "宿务"),
        "CRK": .init(countryCode: "PH", countryName: "菲律宾", cityName: "克拉克"),
        "CGK": .init(countryCode: "ID", countryName: "印度尼西亚", cityName: "雅加达"),
        "DPS": .init(countryCode: "ID", countryName: "印度尼西亚", cityName: "巴厘岛"),
        "PNH": .init(countryCode: "KH", countryName: "柬埔寨", cityName: "金边"),
        "VTE": .init(countryCode: "LA", countryName: "老挝", cityName: "万象"),
        "BWN": .init(countryCode: "BN", countryName: "文莱", cityName: "斯里巴加湾"),
        "ULN": .init(countryCode: "MN", countryName: "蒙古", cityName: "乌兰巴托"),
        "RGN": .init(countryCode: "MM", countryName: "缅甸", cityName: "仰光"),

        // 南亚
        "DEL": .init(countryCode: "IN", countryName: "印度", cityName: "新德里"),
        "BOM": .init(countryCode: "IN", countryName: "印度", cityName: "孟买"),
        "MAA": .init(countryCode: "IN", countryName: "印度", cityName: "金奈"),
        "BLR": .init(countryCode: "IN", countryName: "印度", cityName: "班加罗尔"),
        "HYD": .init(countryCode: "IN", countryName: "印度", cityName: "海得拉巴"),
        "CCU": .init(countryCode: "IN", countryName: "印度", cityName: "加尔各答"),
        "AMD": .init(countryCode: "IN", countryName: "印度", cityName: "艾哈迈达巴德"),
        "COK": .init(countryCode: "IN", countryName: "印度", cityName: "科钦"),
        "CNN": .init(countryCode: "IN", countryName: "印度", cityName: "坎努尔"),
        "NAG": .init(countryCode: "IN", countryName: "印度", cityName: "那格浦尔"),
        "CMB": .init(countryCode: "LK", countryName: "斯里兰卡", cityName: "科伦坡"),
        "DAC": .init(countryCode: "BD", countryName: "孟加拉国", cityName: "达卡"),
        "KTM": .init(countryCode: "NP", countryName: "尼泊尔", cityName: "加德满都"),
        "KHI": .init(countryCode: "PK", countryName: "巴基斯坦", cityName: "卡拉奇"),
        "LHE": .init(countryCode: "PK", countryName: "巴基斯坦", cityName: "拉合尔"),
        "ISB": .init(countryCode: "PK", countryName: "巴基斯坦", cityName: "伊斯兰堡"),

        // 美国
        "SJC": .init(countryCode: "US", countryName: "美国", cityName: "圣何塞"),
        "LAX": .init(countryCode: "US", countryName: "美国", cityName: "洛杉矶"),
        "SFO": .init(countryCode: "US", countryName: "美国", cityName: "旧金山"),
        "SEA": .init(countryCode: "US", countryName: "美国", cityName: "西雅图"),
        "ORD": .init(countryCode: "US", countryName: "美国", cityName: "芝加哥"),
        "DFW": .init(countryCode: "US", countryName: "美国", cityName: "达拉斯"),
        "IAD": .init(countryCode: "US", countryName: "美国", cityName: "阿什本"),
        "EWR": .init(countryCode: "US", countryName: "美国", cityName: "纽瓦克"),
        "JFK": .init(countryCode: "US", countryName: "美国", cityName: "纽约"),
        "BOS": .init(countryCode: "US", countryName: "美国", cityName: "波士顿"),
        "MIA": .init(countryCode: "US", countryName: "美国", cityName: "迈阿密"),
        "ATL": .init(countryCode: "US", countryName: "美国", cityName: "亚特兰大"),
        "DEN": .init(countryCode: "US", countryName: "美国", cityName: "丹佛"),
        "PHX": .init(countryCode: "US", countryName: "美国", cityName: "菲尼克斯"),
        "IAH": .init(countryCode: "US", countryName: "美国", cityName: "休斯敦"),
        "LAS": .init(countryCode: "US", countryName: "美国", cityName: "拉斯维加斯"),
        "PDX": .init(countryCode: "US", countryName: "美国", cityName: "波特兰"),
        "SMF": .init(countryCode: "US", countryName: "美国", cityName: "萨克拉门托"),
        "SAN": .init(countryCode: "US", countryName: "美国", cityName: "圣迭戈"),
        "SLC": .init(countryCode: "US", countryName: "美国", cityName: "盐湖城"),
        "MSP": .init(countryCode: "US", countryName: "美国", cityName: "明尼阿波利斯"),
        "DTW": .init(countryCode: "US", countryName: "美国", cityName: "底特律"),
        "PHL": .init(countryCode: "US", countryName: "美国", cityName: "费城"),
        "CLT": .init(countryCode: "US", countryName: "美国", cityName: "夏洛特"),
        "TPA": .init(countryCode: "US", countryName: "美国", cityName: "坦帕"),
        "BNA": .init(countryCode: "US", countryName: "美国", cityName: "纳什维尔"),
        "AUS": .init(countryCode: "US", countryName: "美国", cityName: "奥斯汀"),
        "MCI": .init(countryCode: "US", countryName: "美国", cityName: "堪萨斯城"),
        "STL": .init(countryCode: "US", countryName: "美国", cityName: "圣路易斯"),
        "IND": .init(countryCode: "US", countryName: "美国", cityName: "印第安纳波利斯"),
        "CMH": .init(countryCode: "US", countryName: "美国", cityName: "哥伦布"),
        "PIT": .init(countryCode: "US", countryName: "美国", cityName: "匹兹堡"),
        "RIC": .init(countryCode: "US", countryName: "美国", cityName: "里士满"),
        "RDU": .init(countryCode: "US", countryName: "美国", cityName: "罗利"),
        "JAX": .init(countryCode: "US", countryName: "美国", cityName: "杰克逊维尔"),
        "MCO": .init(countryCode: "US", countryName: "美国", cityName: "奥兰多"),
        "MSY": .init(countryCode: "US", countryName: "美国", cityName: "新奥尔良"),
        "MEM": .init(countryCode: "US", countryName: "美国", cityName: "孟菲斯"),
        "OMA": .init(countryCode: "US", countryName: "美国", cityName: "奥马哈"),
        "ABQ": .init(countryCode: "US", countryName: "美国", cityName: "阿尔伯克基"),
        "HNL": .init(countryCode: "US", countryName: "美国", cityName: "檀香山"),
        "ANC": .init(countryCode: "US", countryName: "美国", cityName: "安克雷奇"),
        "BUF": .init(countryCode: "US", countryName: "美国", cityName: "布法罗"),
        "TLH": .init(countryCode: "US", countryName: "美国", cityName: "塔拉哈西"),
        "CLE": .init(countryCode: "US", countryName: "美国", cityName: "克利夫兰"),
        "GUM": .init(countryCode: "GU", countryName: "关岛", cityName: "关岛"),

        // 加拿大 / 墨西哥 / 南美
        "YYZ": .init(countryCode: "CA", countryName: "加拿大", cityName: "多伦多"),
        "YVR": .init(countryCode: "CA", countryName: "加拿大", cityName: "温哥华"),
        "YUL": .init(countryCode: "CA", countryName: "加拿大", cityName: "蒙特利尔"),
        "YYC": .init(countryCode: "CA", countryName: "加拿大", cityName: "卡尔加里"),
        "YOW": .init(countryCode: "CA", countryName: "加拿大", cityName: "渥太华"),
        "YWG": .init(countryCode: "CA", countryName: "加拿大", cityName: "温尼伯"),
        "YHZ": .init(countryCode: "CA", countryName: "加拿大", cityName: "哈利法克斯"),
        "MEX": .init(countryCode: "MX", countryName: "墨西哥", cityName: "墨西哥城"),
        "GDL": .init(countryCode: "MX", countryName: "墨西哥", cityName: "瓜达拉哈拉"),
        "QRO": .init(countryCode: "MX", countryName: "墨西哥", cityName: "克雷塔罗"),
        "GRU": .init(countryCode: "BR", countryName: "巴西", cityName: "圣保罗"),
        "GIG": .init(countryCode: "BR", countryName: "巴西", cityName: "里约热内卢"),
        "FOR": .init(countryCode: "BR", countryName: "巴西", cityName: "福塔莱萨"),
        "BSB": .init(countryCode: "BR", countryName: "巴西", cityName: "巴西利亚"),
        "CNF": .init(countryCode: "BR", countryName: "巴西", cityName: "贝洛奥里藏特"),
        "CWB": .init(countryCode: "BR", countryName: "巴西", cityName: "库里蒂巴"),
        "POA": .init(countryCode: "BR", countryName: "巴西", cityName: "阿雷格里港"),
        "SSA": .init(countryCode: "BR", countryName: "巴西", cityName: "萨尔瓦多"),
        "EZE": .init(countryCode: "AR", countryName: "阿根廷", cityName: "布宜诺斯艾利斯"),
        "SCL": .init(countryCode: "CL", countryName: "智利", cityName: "圣地亚哥"),
        "BOG": .init(countryCode: "CO", countryName: "哥伦比亚", cityName: "波哥大"),
        "MDE": .init(countryCode: "CO", countryName: "哥伦比亚", cityName: "麦德林"),
        "LIM": .init(countryCode: "PE", countryName: "秘鲁", cityName: "利马"),
        "UIO": .init(countryCode: "EC", countryName: "厄瓜多尔", cityName: "基多"),
        "PTY": .init(countryCode: "PA", countryName: "巴拿马", cityName: "巴拿马城"),
        "SJO": .init(countryCode: "CR", countryName: "哥斯达黎加", cityName: "圣何塞"),

        // 欧洲
        "LHR": .init(countryCode: "GB", countryName: "英国", cityName: "伦敦"),
        "MAN": .init(countryCode: "GB", countryName: "英国", cityName: "曼彻斯特"),
        "EDI": .init(countryCode: "GB", countryName: "英国", cityName: "爱丁堡"),
        "FRA": .init(countryCode: "DE", countryName: "德国", cityName: "法兰克福"),
        "MUC": .init(countryCode: "DE", countryName: "德国", cityName: "慕尼黑"),
        "BER": .init(countryCode: "DE", countryName: "德国", cityName: "柏林"),
        "DUS": .init(countryCode: "DE", countryName: "德国", cityName: "杜塞尔多夫"),
        "HAM": .init(countryCode: "DE", countryName: "德国", cityName: "汉堡"),
        "TXL": .init(countryCode: "DE", countryName: "德国", cityName: "柏林"),
        "AMS": .init(countryCode: "NL", countryName: "荷兰", cityName: "阿姆斯特丹"),
        "CDG": .init(countryCode: "FR", countryName: "法国", cityName: "巴黎"),
        "MRS": .init(countryCode: "FR", countryName: "法国", cityName: "马赛"),
        "LYS": .init(countryCode: "FR", countryName: "法国", cityName: "里昂"),
        "BOD": .init(countryCode: "FR", countryName: "法国", cityName: "波尔多"),
        "ZRH": .init(countryCode: "CH", countryName: "瑞士", cityName: "苏黎世"),
        "GVA": .init(countryCode: "CH", countryName: "瑞士", cityName: "日内瓦"),
        "MXP": .init(countryCode: "IT", countryName: "意大利", cityName: "米兰"),
        "FCO": .init(countryCode: "IT", countryName: "意大利", cityName: "罗马"),
        "PMO": .init(countryCode: "IT", countryName: "意大利", cityName: "巴勒莫"),
        "MAD": .init(countryCode: "ES", countryName: "西班牙", cityName: "马德里"),
        "BCN": .init(countryCode: "ES", countryName: "西班牙", cityName: "巴塞罗那"),
        "LIS": .init(countryCode: "PT", countryName: "葡萄牙", cityName: "里斯本"),
        "DUB": .init(countryCode: "IE", countryName: "爱尔兰", cityName: "都柏林"),
        "BRU": .init(countryCode: "BE", countryName: "比利时", cityName: "布鲁塞尔"),
        "LUX": .init(countryCode: "LU", countryName: "卢森堡", cityName: "卢森堡"),
        "VIE": .init(countryCode: "AT", countryName: "奥地利", cityName: "维也纳"),
        "PRG": .init(countryCode: "CZ", countryName: "捷克", cityName: "布拉格"),
        "WAW": .init(countryCode: "PL", countryName: "波兰", cityName: "华沙"),
        "BUD": .init(countryCode: "HU", countryName: "匈牙利", cityName: "布达佩斯"),
        "OTP": .init(countryCode: "RO", countryName: "罗马尼亚", cityName: "布加勒斯特"),
        "SOF": .init(countryCode: "BG", countryName: "保加利亚", cityName: "索非亚"),
        "ATH": .init(countryCode: "GR", countryName: "希腊", cityName: "雅典"),
        "SKG": .init(countryCode: "GR", countryName: "希腊", cityName: "塞萨洛尼基"),
        "ARN": .init(countryCode: "SE", countryName: "瑞典", cityName: "斯德哥尔摩"),
        "GOT": .init(countryCode: "SE", countryName: "瑞典", cityName: "哥德堡"),
        "CPH": .init(countryCode: "DK", countryName: "丹麦", cityName: "哥本哈根"),
        "OSL": .init(countryCode: "NO", countryName: "挪威", cityName: "奥斯陆"),
        "HEL": .init(countryCode: "FI", countryName: "芬兰", cityName: "赫尔辛基"),
        "KEF": .init(countryCode: "IS", countryName: "冰岛", cityName: "雷克雅未克"),
        "TLL": .init(countryCode: "EE", countryName: "爱沙尼亚", cityName: "塔林"),
        "RIX": .init(countryCode: "LV", countryName: "拉脱维亚", cityName: "里加"),
        "VNO": .init(countryCode: "LT", countryName: "立陶宛", cityName: "维尔纽斯"),
        "KBP": .init(countryCode: "UA", countryName: "乌克兰", cityName: "基辅"),
        "DME": .init(countryCode: "RU", countryName: "俄罗斯", cityName: "莫斯科"),
        "LED": .init(countryCode: "RU", countryName: "俄罗斯", cityName: "圣彼得堡"),
        "BEG": .init(countryCode: "RS", countryName: "塞尔维亚", cityName: "贝尔格莱德"),
        "ZAG": .init(countryCode: "HR", countryName: "克罗地亚", cityName: "萨格勒布"),
        "BTS": .init(countryCode: "SK", countryName: "斯洛伐克", cityName: "布拉迪斯拉发"),
        "KIV": .init(countryCode: "MD", countryName: "摩尔多瓦", cityName: "基希讷乌"),
        "LCA": .init(countryCode: "CY", countryName: "塞浦路斯", cityName: "拉纳卡"),
        "IST": .init(countryCode: "TR", countryName: "土耳其", cityName: "伊斯坦布尔"),
        "ADB": .init(countryCode: "TR", countryName: "土耳其", cityName: "伊兹密尔"),

        // 大洋洲
        "SYD": .init(countryCode: "AU", countryName: "澳大利亚", cityName: "悉尼"),
        "MEL": .init(countryCode: "AU", countryName: "澳大利亚", cityName: "墨尔本"),
        "BNE": .init(countryCode: "AU", countryName: "澳大利亚", cityName: "布里斯班"),
        "PER": .init(countryCode: "AU", countryName: "澳大利亚", cityName: "珀斯"),
        "ADL": .init(countryCode: "AU", countryName: "澳大利亚", cityName: "阿德莱德"),
        "CBR": .init(countryCode: "AU", countryName: "澳大利亚", cityName: "堪培拉"),
        "AKL": .init(countryCode: "NZ", countryName: "新西兰", cityName: "奥克兰"),
        "CHC": .init(countryCode: "NZ", countryName: "新西兰", cityName: "基督城"),

        // 中东 / 非洲
        "DXB": .init(countryCode: "AE", countryName: "阿联酋", cityName: "迪拜"),
        "AUH": .init(countryCode: "AE", countryName: "阿联酋", cityName: "阿布扎比"),
        "DOH": .init(countryCode: "QA", countryName: "卡塔尔", cityName: "多哈"),
        "BAH": .init(countryCode: "BH", countryName: "巴林", cityName: "麦纳麦"),
        "KWI": .init(countryCode: "KW", countryName: "科威特", cityName: "科威特城"),
        "MCT": .init(countryCode: "OM", countryName: "阿曼", cityName: "马斯喀特"),
        "RUH": .init(countryCode: "SA", countryName: "沙特阿拉伯", cityName: "利雅得"),
        "JED": .init(countryCode: "SA", countryName: "沙特阿拉伯", cityName: "吉达"),
        "DMM": .init(countryCode: "SA", countryName: "沙特阿拉伯", cityName: "达曼"),
        "TLV": .init(countryCode: "IL", countryName: "以色列", cityName: "特拉维夫"),
        "AMM": .init(countryCode: "JO", countryName: "约旦", cityName: "安曼"),
        "BGW": .init(countryCode: "IQ", countryName: "伊拉克", cityName: "巴格达"),
        "CAI": .init(countryCode: "EG", countryName: "埃及", cityName: "开罗"),
        "JNB": .init(countryCode: "ZA", countryName: "南非", cityName: "约翰内斯堡"),
        "CPT": .init(countryCode: "ZA", countryName: "南非", cityName: "开普敦"),
        "DUR": .init(countryCode: "ZA", countryName: "南非", cityName: "德班"),
        "NBO": .init(countryCode: "KE", countryName: "肯尼亚", cityName: "内罗毕"),
        "LOS": .init(countryCode: "NG", countryName: "尼日利亚", cityName: "拉各斯"),
        "CMN": .init(countryCode: "MA", countryName: "摩洛哥", cityName: "卡萨布兰卡"),
        "ALG": .init(countryCode: "DZ", countryName: "阿尔及利亚", cityName: "阿尔及尔"),
        "TUN": .init(countryCode: "TN", countryName: "突尼斯", cityName: "突尼斯"),
        "MRU": .init(countryCode: "MU", countryName: "毛里求斯", cityName: "路易港"),
        "ACC": .init(countryCode: "GH", countryName: "加纳", cityName: "阿克拉"),
        "DKR": .init(countryCode: "SN", countryName: "塞内加尔", cityName: "达喀尔"),
        "ADD": .init(countryCode: "ET", countryName: "埃塞俄比亚", cityName: "亚的斯亚贝巴"),
        "DAR": .init(countryCode: "TZ", countryName: "坦桑尼亚", cityName: "达累斯萨拉姆"),
        "KGL": .init(countryCode: "RW", countryName: "卢旺达", cityName: "基加利")
    ]
}
