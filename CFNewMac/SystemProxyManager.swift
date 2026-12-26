import Foundation

/// macOS 系统代理管理（`/usr/sbin/networksetup`，免 root）：
/// - `apply(port:interfaceName:)` 把当前活跃网络服务（Wi-Fi / USB 网卡 …）的 HTTP / HTTPS / SOCKS 代理
///   指向 `127.0.0.1:<port>`，改动前把原设置备份到磁盘；
/// - `restoreAll()` 断开 / 退出时把每个改过的服务恢复成备份里的原设置；
/// - 上次异常退出（崩溃 / 强杀）遗留的备份，会在下次启动时自动恢复（`restoreLeftoverIfNeeded`）。
final class SystemProxyManager {

    static let shared = SystemProxyManager()

    struct ProxySetting: Codable, Equatable {
        var enabled: Bool = false
        var server: String = ""
        var port: Int = 0
    }

    struct SavedService: Codable, Equatable {
        var service: String
        var web: ProxySetting
        var secureWeb: ProxySetting
        var socks: ProxySetting
        var bypass: [String]
    }

    struct BackupFile: Codable {
        var port: Int = SystemProxyDefaults.mixedPort
        var services: [SavedService] = []
    }

    enum ProxyError: Error {
        case noActiveService
        case networksetupFailed
        case writeBackupFailed

        var message: String {
            switch self {
            case .noActiveService:
                return "未找到可用的网络服务（请在「系统设置 → 网络」确认 Wi-Fi / 以太网已启用）"
            case .networksetupFailed:
                return "networksetup 设置系统代理失败"
            case .writeBackupFailed:
                return "无法保存原系统代理设置的备份"
            }
        }
    }

    private let lock = NSLock()
    private var backups: [String: SavedService] = [:]
    private var appliedPort: Int = SystemProxyDefaults.mixedPort
    private var loaded = false

    private init() {}

    // MARK: - 公共 API

    /// 把当前活跃网络服务的系统代理指向 `127.0.0.1:<port>`
    @discardableResult
    func apply(port: Int, interfaceName: String) -> Result<String, ProxyError> {
        lock.lock()
        defer { lock.unlock() }
        loadBackupsLocked()
        appliedPort = port

        guard let service = SystemProxyManager.activeServiceName(forInterface: interfaceName) else {
            return .failure(.noActiveService)
        }

        if backups[service] == nil {
            let saved = SavedService(
                service: service,
                web: getProxy("-getwebproxy", service: service) ?? ProxySetting(),
                secureWeb: getProxy("-getsecurewebproxy", service: service) ?? ProxySetting(),
                socks: getProxy("-getsocksfirewallproxy", service: service) ?? ProxySetting(),
                bypass: getBypassDomains(service: service)
            )
            backups[service] = saved
            guard saveBackupsLocked() else {
                backups.removeValue(forKey: service)
                return .failure(.writeBackupFailed)
            }
        }

        let ok = run(["-setwebproxy", service, SystemProxyDefaults.listenHost, "\(port)"]) &&
            run(["-setsecurewebproxy", service, SystemProxyDefaults.listenHost, "\(port)"]) &&
            run(["-setsocksfirewallproxy", service, SystemProxyDefaults.listenHost, "\(port)"])
        guard ok else {
            // 至少把 webproxy 的状态恢复回原样再报错
            if let saved = backups[service] {
                restoreProxy("-setwebproxy", "-setwebproxystate", saved.web, service: service)
            }
            return .failure(.networksetupFailed)
        }
        // 本地 / 局域网地址绕过代理
        _ = run(["-setproxybypassdomains", service, "127.0.0.1", "localhost", "*.local", "169.254/16", "192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12"])
        return .success(service)
    }

    /// 把本次会话改过的所有网络服务恢复成原设置（幂等）
    func restoreAll() {
        lock.lock()
        defer { lock.unlock() }
        loadBackupsLocked()
        guard !backups.isEmpty else { return }
        for service in backups.keys {
            restoreServiceLocked(service)
        }
        backups = [:]
        _ = saveBackupsLocked()
    }

    /// 上次异常退出遗留的系统代理：只在代理仍指向 `127.0.0.1:<我们写入的端口>` 时恢复，避免误伤用户新设置。
    /// 返回是否真的恢复了某些服务。
    @discardableResult
    func restoreLeftoverIfNeeded() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        loadBackupsLocked()
        guard !backups.isEmpty else { return false }
        var restoredAny = false
        for (service, _) in backups {
            if let cur = getProxy("-getwebproxy", service: service),
               cur.enabled, cur.server == "127.0.0.1", cur.port == appliedPort {
                restoreServiceLocked(service)
                restoredAny = true
            }
            backups.removeValue(forKey: service)
        }
        _ = saveBackupsLocked()
        return restoredAny
    }

    /// 当前是否有改过的服务等待恢复
    var hasActiveBackups: Bool {
        lock.lock()
        defer { lock.unlock() }
        loadBackupsLocked()
        return !backups.isEmpty
    }

    // MARK: - 备份持久化

    private func loadBackupsLocked() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: SettingsStore.proxyBackupURL()),
              let file = try? JSONDecoder().decode(BackupFile.self, from: data) else { return }
        appliedPort = file.port
        var map: [String: SavedService] = [:]
        for item in file.services { map[item.service] = item }
        backups = map
    }

    @discardableResult
    private func saveBackupsLocked() -> Bool {
        let file = BackupFile(port: appliedPort, services: Array(backups.values))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(file) else { return false }
        do {
            try data.write(to: SettingsStore.proxyBackupURL(), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    // MARK: - 单个服务读写

    private func restoreServiceLocked(_ service: String) {
        guard let saved = backups[service] else { return }
        restoreProxy("-setwebproxy", "-setwebproxystate", saved.web, service: service)
        restoreProxy("-setsecurewebproxy", "-setsecurewebproxystate", saved.secureWeb, service: service)
        restoreProxy("-setsocksfirewallproxy", "-setsocksfirewallproxystate", saved.socks, service: service)
        if saved.bypass.isEmpty {
            _ = run(["-setproxybypassdomains", service, "Empty"])
        } else {
            _ = run(["-setproxybypassdomains", service] + saved.bypass)
        }
    }

    private func restoreProxy(_ setCmd: String, _ stateCmd: String, _ setting: ProxySetting, service: String) {
        if setting.enabled && !setting.server.isEmpty && setting.port > 0 {
            _ = run([setCmd, service, setting.server, "\(setting.port)"])
        } else if setting.enabled {
            _ = run([stateCmd, service, "on"])
        } else {
            _ = run([stateCmd, service, "off"])
        }
    }

    private func getProxy(_ cmd: String, service: String) -> ProxySetting? {
        guard let output = runOutput([cmd, service]) else { return nil }
        var setting = ProxySetting()
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            switch key {
            case "enabled": setting.enabled = value.lowercased() == "yes" || value.lowercased() == "on" || value == "1"
            case "server": setting.server = value
            case "port": setting.port = Int(value) ?? 0
            default: break
            }
        }
        return setting
    }

    private func getBypassDomains(service: String) -> [String] {
        guard let output = runOutput(["-getproxybypassdomains", service]) else { return [] }
        var items: [String] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.contains("There aren't any") || line.localizedCaseInsensitiveContains("no bypass") { continue }
            items.append(line)
        }
        return items
    }

    // MARK: - networksetup 调用

    @discardableResult
    private func run(_ args: [String]) -> Bool {
        runOutput(args) != nil
    }

    private func runOutput(_ args: [String]) -> String? {
        SystemProxyManager.runNetworksetup(args)
    }

    private static func runNetworksetup(_ args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        process.arguments = args
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            return nil
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        _ = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: outData, encoding: .utf8) ?? ""
    }

    // MARK: - 网络服务解析

    /// 读取当前活跃接口对应的网络服务名（如 "Wi-Fi"）
    static func activeServiceName(forInterface interfaceName: String) -> String? {
        let map = serviceMap()
        if !interfaceName.isEmpty, let hit = map.first(where: { $0.device == interfaceName }) {
            return hit.service
        }
        // 回退：第一个物理设备（en*）且启用的服务
        return map.first(where: { $0.device.hasPrefix("en") })?.service
    }

    /// 解析 `networksetup -listnetworkserviceorder` → [(service, device)]（跳过已停用服务）
    static func serviceMap() -> [(service: String, device: String)] {
        guard let output = runNetworksetup(["-listnetworkserviceorder"]) else { return [] }
        var result: [(service: String, device: String)] = []
        var pendingService: String?
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if let parsed = parseServiceLine(line) {
                pendingService = parsed.disabled ? nil : parsed.service
            } else if line.contains("Device:"), let service = pendingService {
                if let device = parseDevice(line) {
                    result.append((service, device))
                }
                pendingService = nil
            }
        }
        return result
    }

    /// "(1) Wi-Fi" → ("Wi-Fi", false)；"(*2) Thunderbolt Bridge" / "(2*) ..." → 已停用
    private static func parseServiceLine(_ line: String) -> (service: String, disabled: Bool)? {
        guard line.hasPrefix("(") else { return nil }
        guard let closeIdx = line.firstIndex(of: ")") else { return nil }
        let inside = String(line[line.index(after: line.startIndex)..<closeIdx])
        let disabled = inside.contains("*")
        let digits = inside.filter { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        var rest = String(line[line.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
        if rest.hasSuffix("*") { rest.removeLast() }
        rest = rest.trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        return (rest, disabled)
    }

    /// "(Hardware Port: Wi-Fi, Device: en0)" → "en0"
    private static func parseDevice(_ line: String) -> String? {
        guard let range = line.range(of: "Device:") else { return nil }
        var rest = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if rest.hasSuffix(")") { rest.removeLast() }
        return rest.trimmingCharacters(in: .whitespaces)
    }
}
