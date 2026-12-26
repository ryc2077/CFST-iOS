import Foundation
import Libbox

/// App 进程内「临时探测服务」：用 Libbox 在 App 进程里启动一个无 TUN 的 sing-box 实例
/// （仅 127.0.0.1 的 mixed 入站 + 各候选出站），供 Stage-2 真·实测使用。
///
/// iOS 与 Android 的差异：Android 可以用 VpnService.protect 绕过主隧道；iOS 上 App 进程的流量
/// 在隧道已连接时会被主隧道接管，因此：
/// - **未连接**时（首次连接的优选流程）：App 进程直接连物理网络 → 用本类起临时探测服务；
/// - **已连接**时（太慢了 · 重测 / 定时 / 切网）：不在 App 进程探测，改为把前 8 个候选叠加进
///   主隧道配置（`TunnelProbePortServer`），由扩展进程内完成探测（扩展自己的 socket 天然绕过其 TUN）。
final class EphemeralProbePortServer: ProbePortServer {

    private static let setupLock = NSLock()
    private static var didSetup = false

    private var commandServer: LibboxCommandServer?
    private var platformInterface: ProbePlatformInterface?
    private let node: CfNewNode
    private let lock = NSLock()

    init(node: CfNewNode) {
        self.node = node
    }

    private func ensureSetup() -> Bool {
        EphemeralProbePortServer.setupLock.lock()
        defer { EphemeralProbePortServer.setupLock.unlock() }
        if EphemeralProbePortServer.didSetup, commandServer != nil {
            return true
        }
        if EphemeralProbePortServer.didSetup {
            // 已 setup 过但 commandServer 被释放：只重建 command server
            let pi = ProbePlatformInterface()
            var error: NSError?
            guard let cs = LibboxNewCommandServer(pi, pi, &error), error == nil else { return false }
            do {
                try cs.start()
            } catch {
                return false
            }
            platformInterface = pi
            commandServer = cs
            return true
        }

        let paths = SettingsStore.libboxPaths(flavor: "probe")
        let options = LibboxSetupOptions()
        options.basePath = paths.base
        options.workingPath = paths.working
        options.tempPath = paths.temp
        options.logMaxLines = 200
        options.debug = false
        options.crashReportSource = ""
        let info = Bundle.main.infoDictionary
        options.appVersion = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        options.appMarketingVersion = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        options.oomKillerEnabled = false
        options.powerReportEnabled = false

        var setupError: NSError?
        LibboxSetup(options, &setupError)
        if setupError != nil {
            return false
        }
        EphemeralProbePortServer.didSetup = true

        let pi = ProbePlatformInterface()
        var error: NSError?
        guard let cs = LibboxNewCommandServer(pi, pi, &error), error == nil else { return false }
        do {
            try cs.start()
        } catch {
            return false
        }
        platformInterface = pi
        commandServer = cs
        return true
    }

    func start(candidates: [String], ports: [Int]) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !candidates.isEmpty, candidates.count == ports.count else { return false }
        guard ensureSetup(), let cs = commandServer else { return false }
        let overlay = SingBoxConfigBuilder.ProbeOverlay(candidates: candidates, ports: ports)
        let config = SingBoxConfigBuilder.buildStandaloneProbeConfig(node, probe: overlay)
        let json = SingBoxConfigBuilder.jsonString(config)
        do {
            let override = LibboxOverrideOptions()
            try cs.startOrReloadService(json, options: override)
            return true
        } catch {
            return false
        }
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        try? commandServer?.closeService()
    }
}
