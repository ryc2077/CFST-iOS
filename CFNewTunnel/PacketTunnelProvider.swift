import Foundation
import NetworkExtension
import Libbox

/// CFNew 优选 的 PacketTunnel 扩展：
/// - 用真实 sing-box（Libbox.xcframework 1.14.11）承载 TUN 隧道；
/// - 与 App 通过 `sendProviderMessage`（JSON 消息）交互：热切换配置 / 触发后台优选（太慢了 / 定时 / 切网）；
/// - 隧道已连接时，优选（Stage-1 直连测速 + Stage-2 真·实测）都在扩展进程内完成：
///   扩展自己的 socket 不会回流进本扩展创建的 TUN，因此测到的就是物理网络直连延迟/速度。
final class PacketTunnelProvider: NEPacketTunnelProvider {

    private var commandServer: LibboxCommandServer?
    private var platformInterface: TunnelPlatformInterface?
    private var optimizer: Optimizer?
    private let stateLock = NSLock()
    private let workQueue = DispatchQueue(label: "com.cfst.cfnew.tunnel.work")

    private func makeError(_ message: String) -> NSError {
        NSError(domain: "CFNewTunnel", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // MARK: - Tunnel lifecycle

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        guard let configContent = SettingsStore.readPendingConfig() else {
            completionHandler(makeError("没有待应用的配置（pending-config.json 缺失）"))
            return
        }

        let paths = SettingsStore.libboxPaths(flavor: "tunnel")
        let setupOptions = LibboxSetupOptions()
        setupOptions.basePath = paths.base
        setupOptions.workingPath = paths.working
        setupOptions.tempPath = paths.temp
        setupOptions.logMaxLines = 1000
        setupOptions.debug = false
        setupOptions.crashReportSource = "NetworkExtension"
        let info = Bundle.main.infoDictionary
        setupOptions.appVersion = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        setupOptions.appMarketingVersion = (info?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        setupOptions.oomKillerEnabled = false
        setupOptions.powerReportEnabled = false

        var setupError: NSError?
        LibboxSetup(setupOptions, &setupError)
        if let setupError = setupError {
            completionHandler(setupError)
            return
        }

        let platform = TunnelPlatformInterface(provider: self)
        platformInterface = platform

        var serverError: NSError?
        guard let server = LibboxNewCommandServer(platform, platform, &serverError), serverError == nil else {
            completionHandler(serverError ?? makeError("创建 CommandServer 失败"))
            return
        }
        commandServer = server
        do {
            try server.start()
        } catch {
            completionHandler(error)
            return
        }
        do {
            let override = LibboxOverrideOptions()
            try server.startOrReloadService(configContent, options: override)
        } catch {
            completionHandler(error)
            return
        }
        completionHandler(nil)
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        stateLock.lock()
        let running = optimizer
        optimizer = nil
        stateLock.unlock()
        running?.cancel()
        try? commandServer?.closeService()
        commandServer?.close()
        commandServer = nil
        completionHandler()
    }

    // MARK: - App messages

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard let message = TunnelMessage.decode(messageData) else {
            completionHandler?(TunnelReply(ok: false, error: "无法解析消息").encode())
            return
        }
        switch message.type {
        case TunnelMessageType.ping.rawValue:
            completionHandler?(TunnelReply(ok: true, version: LibboxVersion()).encode())

        case TunnelMessageType.applyConfig.rawValue:
            completionHandler?(applyPendingConfig().encode())

        case TunnelMessageType.optimize.rawValue:
            startOptimize(message)
            completionHandler?(TunnelReply(ok: true).encode())

        case TunnelMessageType.cancelOptimize.rawValue:
            cancelOptimize()
            completionHandler?(TunnelReply(ok: true).encode())

        default:
            completionHandler?(TunnelReply(ok: false, error: "未知消息类型：\(message.type)").encode())
        }
    }

    private func cancelOptimize() {
        stateLock.lock()
        let running = optimizer
        optimizer = nil
        stateLock.unlock()
        running?.cancel()
    }

    private func applyPendingConfig() -> TunnelReply {
        guard let server = commandServer else {
            return TunnelReply(ok: false, error: "隧道命令服务尚未就绪")
        }
        guard let config = SettingsStore.readPendingConfig() else {
            return TunnelReply(ok: false, error: "没有待应用的配置")
        }
        cancelOptimize()
        do {
            let override = LibboxOverrideOptions()
            try server.startOrReloadService(config, options: override)
            return TunnelReply(ok: true)
        } catch {
            return TunnelReply(ok: false, error: error.localizedDescription)
        }
    }

    // MARK: - Connected-state optimize (Stage-1 + Stage-2 都在扩展进程里跑)

    private func startOptimize(_ message: TunnelMessage) {
        guard let server = commandServer,
              let node = message.node,
              let config = message.config,
              let generation = message.generation else {
            return
        }
        let reason = message.reason ?? .manual
        let settings = message.settings ?? CfNewSettings()
        let route = settings.routeOptions()
        let activeServer = (message.currentIp?.isEmpty == false) ? (message.currentIp ?? node.server) : node.server
        let activeNode = node.withServer(activeServer, newPort: config.port)

        cancelOptimize()

        let newOptimizer = Optimizer(probeServerProvider: {
            guard config.realProbeEnabled, config.probeTarget.runsStage2Probe else { return nil }
            return TunnelProbePortServer(commandServer: server, node: activeNode, routeOptions: route)
        })
        stateLock.lock()
        optimizer = newOptimizer
        stateLock.unlock()

        var snapshot = OptimizeStateFile(
            generation: generation,
            phase: "running",
            reason: reason,
            optimizeStage: reason.label,
            progressCurrent: 0,
            progressTotal: 0,
            progressIp: "",
            progressStatus: "准备优选…",
            activeIp: nil,
            activeResult: nil,
            candidatePool: [],
            rankingNote: nil,
            error: nil,
            updatedAt: Date().timeIntervalSince1970 * 1000.0
        )
        SettingsStore.writeOptimizeState(snapshot)

        newOptimizer.run(
            config: config,
            node: node,
            onProgress: { progress in
                snapshot.phase = "running"
                snapshot.progressCurrent = progress.current
                snapshot.progressTotal = progress.total
                snapshot.progressIp = progress.currentIp
                snapshot.progressStatus = progress.status
                snapshot.updatedAt = Date().timeIntervalSince1970 * 1000.0
                SettingsStore.writeOptimizeState(snapshot)
            },
            onComplete: { [weak self] outcome in
                self?.finishOptimize(
                    generation: generation,
                    reason: reason,
                    config: config,
                    activeNode: activeNode,
                    route: route,
                    server: server,
                    outcome: outcome
                )
            }
        )
    }

    private func finishOptimize(
        generation: Int,
        reason: SwitchReason,
        config: OptimizeConfig,
        activeNode: CfNewNode,
        route: SingBoxConfigBuilder.RouteOptions,
        server: LibboxCommandServer,
        outcome: OptimizeOutcome
    ) {
        func writeError(_ message: String) {
            let state = OptimizeStateFile(
                generation: generation,
                phase: "error",
                reason: reason,
                optimizeStage: reason.label,
                progressCurrent: 0,
                progressTotal: 0,
                progressIp: "",
                progressStatus: "就绪",
                activeIp: nil,
                activeResult: nil,
                candidatePool: [],
                rankingNote: nil,
                error: message,
                updatedAt: Date().timeIntervalSince1970 * 1000.0
            )
            SettingsStore.writeOptimizeState(state)
        }

        if outcome.cancelled {
            writeError("已取消")
            return
        }
        if let error = outcome.error {
            writeError(error)
            return
        }

        let target = config.targetCountryCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let filtered: [SpeedTestResult]
        if target.isEmpty {
            filtered = outcome.results
        } else {
            filtered = outcome.results.filter { $0.countryCode.uppercased() == target }
        }
        if filtered.isEmpty {
            if !target.isEmpty {
                let flag = ColoCountryMapper.flagEmoji(for: target)
                let name = ColoCountryMapper.countryName(for: target)
                writeError("未找到 \(flag) \(name) 机房的可用 IP（已测试 \(outcome.results.count) 个），可尝试增大测速数量、切到双栈或改选「🌐 不限国家」")
            } else {
                writeError("本次优选没有找到可用 IP")
            }
            return
        }

        let ranked = IpRanker.sort(filtered)
        let pool = Array(ranked.prefix(9))
        guard let best = ranked.first else {
            writeError("本次优选没有找到可用 IP")
            return
        }

        let rankingNote: String?
        if config.probeTarget.runsStage2Probe && IpRanker.isRealProbeFallback(ranked) {
            rankingNote = config.probeTarget.fallbackNotice
        } else if IpRanker.isLatencyFallback(ranked) {
            rankingNote = IpRanker.fallbackNotice(downloadTestEnabled: config.enableDownloadTest)
        } else {
            rankingNote = nil
        }

        let finalNode = activeNode.withServer(best.ipAddress, newPort: config.port)
        let finalJSON = SingBoxConfigBuilder.buildConfigJSON(finalNode, options: route)
        do {
            let override = LibboxOverrideOptions()
            try server.startOrReloadService(finalJSON, options: override)
        } catch {
            writeError("应用新配置失败：\(error.localizedDescription)")
            return
        }
        SettingsStore.writePendingConfig(finalJSON)

        let state = OptimizeStateFile(
            generation: generation,
            phase: "done",
            reason: reason,
            optimizeStage: "",
            progressCurrent: 0,
            progressTotal: 0,
            progressIp: "",
            progressStatus: "优选完成",
            activeIp: best.ipAddress,
            activeResult: best,
            candidatePool: pool,
            rankingNote: rankingNote,
            error: nil,
            updatedAt: Date().timeIntervalSince1970 * 1000.0
        )
        SettingsStore.writeOptimizeState(state)
    }
}
