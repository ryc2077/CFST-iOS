import Foundation
import CoreTelephony

/// 运营商名称读取（零新增危险权限）：
/// - 只读 `serviceSubscriberCellularProviders` 的 carrierName（与 Android getNetworkOperatorName 对齐）；
/// - 全部异常安全兜底：平板 / 纯 WiFi / 无 SIM / 无电话服务 → 返回 `""`；
/// - 过滤 `"--"` / `"null"` / `"unknown"` / 空串，并做长度截断。
enum CarrierInfo {

    static func currentName() -> String {
        let info = CTTelephonyNetworkInfo()
        var candidates: [String] = []
        if let providers = info.serviceSubscriberCellularProviders {
            for (_, carrier) in providers {
                candidates.append(carrier.carrierName ?? "")
            }
        }
        for raw in candidates {
            let cleaned = sanitize(raw)
            if !cleaned.isEmpty { return cleaned }
        }
        return ""
    }

    /// 清洗原始值：去空白；忽略 "--" / null / unknown / 空串；最多 32 字符
    static func sanitize(_ raw: String?) -> String {
        let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        let lower = s.lowercased()
        if lower == "null" || lower == "unknown" || s == "--" { return "" }
        return String(s.prefix(32))
    }
}
