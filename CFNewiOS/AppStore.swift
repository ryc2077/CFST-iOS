import Foundation
import Combine
import NetworkExtension

/// 应用核心状态与业务逻辑（对应 Android CfNewController）。
///
/// ObservableObject 约定：`objectWillChange.send()` 必须在值变更**之前**发出（`mutate` 内先 send 再改），
/// 否则 SwiftUI 可能拿到已经变更后的值，导致 IP 模式 / 国家筛选 / 设置项等界面看起来“点了没反应”。
final class AppStore: ObservableObject {

    private(set) var state = AppState()

    // MARK: - Internal state

    private var generation: Int = 0
    private var isOptimizingNow = false
    private var abortedByNewer = false
    private var expectingStop = false
    private var waitingExtensionOptimize = false
    private var localOptimizer: Optimizer?
    private var pendingRequests: [(reason: SwitchReason, generation: Int)] = []
    private var networkDebounce: DispatchWorkItem?
    private var reapplyWork: DispatchWorkItem?
    private var timer: Timer?
    private var prevNetworkLabel: String?
    private var started = false

    private let httpClient: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }()

    // MARK: - Init

    init() {
        mutate { state in
            let migratedProbeTarget = SettingsStore.applyStoredSettings(to: &state)
            if migratedProbeTarget {
                // v1.0.2 一次性迁移：旧候选池可能带 Stage-2 实测/回退标签，清掉等下次优选重建
                SettingsStore.clearCachedCandidatePool()
            }
            self.restoreLastActive(&state)
            state.networkLabel = NetworkMonitor.shared.label
        }
        if let cached = SettingsStore.subscriptionCache {
            let parsed = SubscriptionParser.parse(cached)
            if !parsed.nodes.isEmpty {
                mutate { s in
                    s.nodes = parsed.nodes
                    s.subscriptionSummary = parsed.countText + (parsed.format.isEmpty ? "" : " · \(parsed.format)")
                    s.subscriptionWarning = parsed.xhttpHint ?? parsed.warning
                    s.parsedFormat = parsed.format
                    if !s.nodes.contains(where: { $0.stableKey == s.selectedNodeKey }) {
                        s.selectedNodeKey = parsed.nodes.first?.stableKey ?? ""
                    }
                }
            }
        }
        start()
    }

    private func mutate(_ block: (inout AppState) -> Void) {
        objectWillChange.send()
        block(&state)
    }

    private func onMain(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    private func nowMs() -> TimeInterval {
        Date().timeIntervalSince1970 * 1000.0
    }

    private func start() {
        if started { return }
        started = true

        NetworkMonitor.shared.onChange = { [weak self] label in
            self?.handleNetworkChange(label)
        }
        NetworkMonitor.shared.start()

        TunnelManager.shared.onStatusChange = { [weak self] status in
            self?.handleTunnelStatus(status)
        }
        TunnelManager.shared.loadManager { _, _ in }

        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let s = state
        if waitingExtensionOptimize {
            pollOptimizeStateFile()
        }
        if s.vpnStatus == .connected {
            let now = nowMs()
            if s.isPeriodicOptimizationDue(now) {
                let next = nextAutoOptimizeAt(now: now, periodicIntervalMs: s.periodicIntervalMs, keepConnection: s.keepConnection)
                mutate { $0.nextAutoOptimizeAt = next }
                enqueue(.periodic)
            }
        }
    }

    // MARK: - Active state persistence

    private func restoreLastActive(_ s: inout AppState) {
        let d = SettingsStore.defaults
        if let ip = d.string(forKey: "last_active_ip"), !ip.isEmpty { s.activeIp = ip }
        if let data = d.data(forKey: "last_active_result"),
           let result = try? JSONDecoder().decode(SpeedTestResult.self, from: data) {
            s.activeResult = result
            if s.activeIp.isEmpty { s.activeIp = result.ipAddress }
        }
        if let data = d.data(forKey: "last_candidate_pool"),
           let pool = try? JSONDecoder().decode([SpeedTestResult].self, from: data) {
            s.candidatePool = pool
        }
        s.lastOptimizeAt = d.double(forKey: "last_optimize_at")
    }

    private func persistActive() {
        let d = SettingsStore.defaults
        d.set(state.activeIp, forKey: "last_active_ip")
        if let result = state.activeResult, let data = try? JSONEncoder().encode(result) {
            d.set(data, forKey: "last_active_result")
        }
        if let data = try? JSONEncoder().encode(state.candidatePool) {
            d.set(data, forKey: "last_candidate_pool")
        }
        d.set(state.lastOptimizeAt, forKey: "last_optimize_at")
    }

    // MARK: - Subscription

    func setSubscriptionUrl(_ url: String) {
        mutate { $0.subscriptionUrl = url }
        SettingsStore.saveSettings(state)
    }

    func fetchSubscription() {
        let raw = state.subscriptionUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            toast("请先填写订阅链接，或直接粘贴 vless:// / trojan:// 节点链接")
            return
        }
        if state.isFetchingSubscription { return }
        mutate { $0.isFetchingSubscription = true; $0.subscriptionSummary = "正在拉取订阅…"; $0.subscriptionWarning = nil }

        if isInlineSubscription(raw) {
            handleSubscriptionContent(raw)
            return
        }

        guard let url = URL(string: raw) else {
            mutate { $0.isFetchingSubscription = false; $0.subscriptionSummary = "订阅链接格式不正确"; $0.subscriptionWarning = nil }
            return
        }
        var request = URLRequest(url: url)
        request.setValue("v2rayN/6.30", forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        httpClient.dataTask(with: request) { [weak self] data, response, error in
            guard let self = self else { return }
            if let error = error {
                DispatchQueue.main.async {
                    self.mutate { $0.isFetchingSubscription = false; $0.subscriptionSummary = "拉取失败：\(error.localizedDescription)"; $0.subscriptionWarning = nil }
                    self.toast("订阅拉取失败：\(error.localizedDescription)")
                }
                return
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                DispatchQueue.main.async {
                    self.mutate { $0.isFetchingSubscription = false; $0.subscriptionSummary = "拉取失败：HTTP \(http.statusCode)"; $0.subscriptionWarning = nil }
                    self.toast("订阅拉取失败：HTTP \(http.statusCode)")
                }
                return
            }
            let content = String(data: data ?? Data(), encoding: .utf8) ?? ""
            DispatchQueue.main.async { self.handleSubscriptionContent(content) }
        }.resume()
    }

    private func handleSubscriptionContent(_ content: String) {
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            mutate { $0.isFetchingSubscription = false; $0.subscriptionSummary = "订阅返回为空"; $0.subscriptionWarning = nil }
            return
        }
        let parsed = SubscriptionParser.parse(content)
        if parsed.nodes.isEmpty {
            mutate {
                $0.isFetchingSubscription = false
                $0.subscriptionSummary = "未解析到可用节点"
                $0.subscriptionWarning = parsed.xhttpHint ?? parsed.warning ?? "订阅里没有可用的 VLESS/Trojan WS 节点"
            }
            return
        }
        SettingsStore.saveSubscriptionCache(content)
        let currentSelected = state.selectedNodeKey
        let keep = parsed.nodes.contains(where: { $0.stableKey == currentSelected })
        let selected = keep ? currentSelected : (parsed.nodes.first?.stableKey ?? "")
        mutate { s in
            s.isFetchingSubscription = false
            s.nodes = parsed.nodes
            s.selectedNodeKey = selected
            s.subscriptionSummary = parsed.countText + (parsed.format.isEmpty ? "" : " · \(parsed.format)")
            s.subscriptionWarning = parsed.xhttpHint ?? parsed.warning
            s.parsedFormat = parsed.format
        }
        SettingsStore.saveSettings(state)
        toast("已拉取 \(parsed.nodes.count) 个节点")
    }

    private func isInlineSubscription(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.hasPrefix("vless://") || lower.hasPrefix("trojan://") || text.hasPrefix("{") ||
            text.hasPrefix("proxies:") || text.contains("\n") || !text.contains("://")
    }

    func selectNode(_ stableKey: String) {
        guard let node = state.nodes.first(where: { $0.stableKey == stableKey }) else { return }
        mutate { $0.selectedNodeKey = node.stableKey }
        SettingsStore.saveSettings(state)
        if state.vpnStatus == .connected {
            toast("已切换节点「\(node.displayName)」，正在重新优选…")
            enqueue(.manual)
        }
    }

    // MARK: - Connect / disconnect

    func connect() {
        let s = state
        if s.isActiveOrBusy { return }
        if s.nodes.isEmpty {
            toast("请先填写订阅链接并点击「拉取节点」")
            return
        }
        if s.selectedNode == nil {
            toast("订阅里没有可用节点")
            return
        }
        mutate { $0.vpnStatus = .optimizing; $0.vpnError = nil }
        enqueue(.first, force: true)
    }

    func disconnect() {
        invalidateForDisconnect()
        networkDebounce?.cancel()
        networkDebounce = nil
        reapplyWork?.cancel()
        reapplyWork = nil
        if localOptimizer != nil {
            localOptimizer?.cancel()
            localOptimizer = nil
        }
        if waitingExtensionOptimize {
            TunnelManager.shared.sendMessage(TunnelMessage(type: TunnelMessageType.cancelOptimize.rawValue)) { _ in }
        }
        waitingExtensionOptimize = false
        localOptimizingCleanup()
        expectingStop = true
        TunnelManager.shared.stopTunnel()
        mutate { s in
            s.vpnStatus = .disconnected
            s.activeIp = ""
            s.activeResult = nil
            s.activeSince = 0
            s.nextAutoOptimizeAt = 0
            s.keepConnection = false
            s.isOptimizing = false
            s.optimizeStage = ""
            s.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "就绪")
        }
        persistActive()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.expectingStop = false
        }
    }

    private func localOptimizingCleanup() {
        let was = isOptimizingNow
        isOptimizingNow = false
        if was { abortedByNewer = false }
    }

    func onSlowButtonPressed() {
        let s = state
        if s.vpnStatus != .connected && s.vpnStatus != .connecting {
            toast("请先连接")
            return
        }
        toast("正在重新优选…")
        enqueue(.slow)
    }

    /// 主界面「连接保持」：暂停定时优选；切网、太慢了重测和候选池手切不受影响。
    func setKeepConnection(_ enabled: Bool) {
        if state.keepConnection == enabled { return }
        if enabled && isOptimizingNow && state.optimizeStage == SwitchReason.periodic.label {
            abortedByNewer = true
            localOptimizer?.cancel()
            if waitingExtensionOptimize {
                TunnelManager.shared.sendMessage(TunnelMessage(type: TunnelMessageType.cancelOptimize.rawValue)) { _ in }
            }
        }
        let now = nowMs()
        mutate { s in
            s.keepConnection = enabled
            s.nextAutoOptimizeAt = s.isConnected ? nextAutoOptimizeAt(now: now, periodicIntervalMs: s.periodicIntervalMs, keepConnection: enabled) : 0
        }
    }

    func manualReoptimize() {
        if state.vpnStatus != .connected {
            toast("连接后才能重新优选")
            return
        }
        enqueue(.manual)
    }

    func switchToCandidate(_ result: SpeedTestResult) {
        let s = state
        if s.vpnStatus != .connected {
            toast("连接后才能切换候选 IP")
            return
        }
        if result.ipAddress == s.activeIp {
            toast("已经是当前 IP")
            return
        }
        _ = applyIpToTunnel(result, reason: .manual)
    }

    // MARK: - Optimize scheduling

    private func invalidateForDisconnect() {
        generation += 1
    }

    private func invalidateForManualSwitch() {
        generation += 1
        if isOptimizingNow { abortedByNewer = true; localOptimizer?.cancel() }
    }

    private func isStale(_ gen: Int) -> Bool {
        gen != generation
    }

    private func enqueue(_ reason: SwitchReason, force: Bool = false) {
        if state.isBlockedByKeepConnection(reason) { return }
        let gen = generation
        if reason == .slow {
            if isOptimizingNow {
                abortedByNewer = true
                localOptimizer?.cancel()
                if waitingExtensionOptimize {
                    TunnelManager.shared.sendMessage(TunnelMessage(type: TunnelMessageType.cancelOptimize.rawValue)) { _ in }
                    waitingExtensionOptimize = false
                    isOptimizingNow = false
                }
            }
            pendingRequests.append((reason, gen))
            drain()
            return
        }
        if !force && isOptimizingNow {
            if reason == .periodic {
                let now = nowMs()
                mutate { $0.nextAutoOptimizeAt = nextAutoOptimizeAt(now: now, periodicIntervalMs: $0.periodicIntervalMs, keepConnection: $0.keepConnection) }
            }
            return
        }
        pendingRequests.append((reason, gen))
        drain()
    }

    private func drain() {
        if isOptimizingNow { return }
        while !pendingRequests.isEmpty {
            let req = pendingRequests.removeFirst()
            if isStale(req.generation) { continue }
            if state.isBlockedByKeepConnection(req.reason) { continue }
            handleOptimize(req.reason, req.generation)
            return
        }
    }

    private func currentOptimizeConfig() -> OptimizeConfig {
        OptimizeConfig(
            testCount: state.testCount,
            pingCount: state.pingCount,
            pingTimeout: 600,
            maxConcurrentPings: state.maxConcurrentPings,
            enableDownloadTest: state.enableDownloadTest,
            downloadTestCount: state.downloadTestCount,
            downloadDuration: state.downloadDuration,
            maxConcurrentDownloads: 5,
            speedLimit: state.speedLimit,
            latencyLimit: state.latencyLimit,
            port: state.port,
            targetCountryCode: state.targetCountryCode,
            ipMode: state.ipMode,
            realProbeEnabled: state.realProbeEnabled,
            probeTarget: state.probeTarget,
            realProbeTopN: RealProbeSpec.topN
        )
    }

    private func handleOptimize(_ reason: SwitchReason, _ gen: Int) {
        if isStale(gen) { drain(); return }
        if state.isBlockedByKeepConnection(reason) { drain(); return }
        abortedByNewer = false
        isOptimizingNow = true
        let wasConnected = state.vpnStatus == .connected && TunnelManager.shared.isConnected
        let node = state.selectedNode

        mutate { s in
            s.isOptimizing = true
            s.optimizeStage = reason.label
            s.vpnError = nil
            s.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "准备优选…")
        }

        guard let baseNode = node else {
            isOptimizingNow = false
            finishWithError("未选择节点，请重新拉取订阅", reason: reason, gen: gen, wasConnected: wasConnected)
            return
        }
        let config = currentOptimizeConfig()

        if wasConnected {
            // 已连接：交给扩展进程（扩展自己的 socket 绕过其 TUN，Stage-1 直连测速 + Stage-2 真·实测 + 热重载）
            var msg = TunnelMessage(type: TunnelMessageType.optimize.rawValue)
            msg.generation = gen
            msg.reason = reason
            msg.node = baseNode
            msg.config = config
            msg.settings = state.settingsSnapshot()
            msg.currentIp = state.activeIp
            waitingExtensionOptimize = true
            TunnelManager.shared.sendMessage(msg) { [weak self] reply in
                guard let self = self else { return }
                if reply?.ok != true {
                    self.waitingExtensionOptimize = false
                    self.isOptimizingNow = false
                    self.mutate { $0.isOptimizing = false; $0.optimizeStage = "" }
                    self.toast("优选失败：\(reply?.error ?? "扩展未响应")")
                    self.drain()
                }
            }
            return
        }

        // 未连接：在 App 进程内完成 Stage-1 + Stage-2（App 进程流量此时直连物理网络）
        let portNode = baseNode.withServer(baseNode.server, newPort: config.port)
        let optimizer = Optimizer(probeServerProvider: { [weak self] in
            guard let self = self, self.state.realProbeEnabled, self.state.probeTarget.runsStage2Probe else { return nil }
            return EphemeralProbePortServer(node: portNode)
        })
        localOptimizer = optimizer
        optimizer.run(
            config: config,
            node: portNode,
            onProgress: { [weak self] progress in
                guard let self = self else { return }
                self.onMain {
                    guard !self.isStale(gen) else { return }
                    self.mutate { $0.progress = progress }
                }
            },
            onComplete: { [weak self] outcome in
                guard let self = self else { return }
                self.onMain {
                    self.localOptimizer = nil
                    self.finishLocalOptimize(outcome, reason: reason, gen: gen)
                }
            }
        )
    }

    private func finishWithError(_ message: String, reason: SwitchReason, gen: Int, wasConnected: Bool) {
        if isStale(gen) { drain(); return }
        if wasConnected && state.vpnStatus == .connected {
            mutate { $0.isOptimizing = false; $0.optimizeStage = "" }
            toast("本次优选未找到更优 IP，保持当前连接（\(message)）")
            let now = nowMs()
            mutate { $0.nextAutoOptimizeAt = nextAutoOptimizeAt(now: now, periodicIntervalMs: $0.periodicIntervalMs, keepConnection: $0.keepConnection) }
        } else {
            mutate { s in
                s.vpnStatus = .disconnected
                s.keepConnection = false
                s.isOptimizing = false
                s.optimizeStage = ""
                s.vpnError = message
                s.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "就绪")
            }
            toast(message)
        }
        drain()
    }

    private func finishLocalOptimize(_ outcome: OptimizeOutcome, reason: SwitchReason, gen: Int) {
        if isStale(gen) {
            isOptimizingNow = false
            drain()
            return
        }
        if outcome.cancelled {
            isOptimizingNow = false
            mutate { $0.isOptimizing = false; $0.optimizeStage = ""; $0.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "就绪") }
            drain()
            return
        }
        if let error = outcome.error {
            isOptimizingNow = false
            finishWithError(error, reason: reason, gen: gen, wasConnected: false)
            return
        }
        let s = state
        let target = s.targetCountryCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let filtered: [SpeedTestResult]
        if target.isEmpty {
            filtered = outcome.results
        } else {
            filtered = outcome.results.filter { $0.countryCode.uppercased() == target }
        }
        if filtered.isEmpty {
            isOptimizingNow = false
            let message: String
            if !target.isEmpty {
                let flag = ColoCountryMapper.flagEmoji(for: target)
                let name = ColoCountryMapper.countryName(for: target)
                message = "未找到 \(flag) \(name) 机房的可用 IP（已测试 \(outcome.results.count) 个），可尝试增大测速数量、切到双栈或改选「🌐 不限国家」"
            } else {
                message = "本次优选没有找到可用 IP"
            }
            finishWithError(message, reason: reason, gen: gen, wasConnected: false)
            return
        }

        let ranked = IpRanker.sort(filtered)
        let pool = Array(ranked.prefix(9))
        guard let best = ranked.first, let node = state.selectedNode else {
            isOptimizingNow = false
            finishWithError("未选择节点，请重新拉取订阅", reason: reason, gen: gen, wasConnected: false)
            return
        }
        let rankingNote: String?
        if s.probeTarget.runsStage2Probe && IpRanker.isRealProbeFallback(ranked) {
            rankingNote = s.probeTarget.fallbackNotice
        } else if IpRanker.isLatencyFallback(ranked) {
            rankingNote = IpRanker.fallbackNotice(downloadTestEnabled: s.enableDownloadTest)
        } else {
            rankingNote = nil
        }

        let configJSON = SingBoxConfigBuilder.buildConfigJSON(node.withServer(best.ipAddress, newPort: s.port), options: s.settingsSnapshot().routeOptions())
        let prevIp = s.activeIp
        mutate { st in
            st.candidatePool = pool
            st.rankingNote = rankingNote
            st.activeIp = best.ipAddress
            st.activeResult = best
            st.activeNodeKey = node.stableKey
            st.lastOptimizeAt = nowMs()
            st.isOptimizing = false
            st.optimizeStage = ""
            st.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "优选完成")
            st.vpnStatus = .connecting
        }
        persistActive()
        if let note = rankingNote { toast(note) }
        let changed = reason == .first || prevIp != best.ipAddress || prevIp.isEmpty
        if changed { recordSwitch(reason: reason, fromIp: prevIp, result: best) }

        SettingsStore.writePendingConfig(configJSON)
        TunnelManager.shared.startTunnel { [weak self] error in
            guard let self = self else { return }
            self.isOptimizingNow = false
            if let error = error {
                self.mutate { st in
                    st.vpnStatus = .disconnected
                    st.vpnError = "隧道启动失败：\(error.localizedDescription)"
                }
                self.toast("隧道启动失败：\(error.localizedDescription)")
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 20.0) { [weak self] in
                    guard let self = self else { return }
                    if self.state.vpnStatus == .connecting {
                        self.mutate { st in
                            st.vpnStatus = .disconnected
                            st.vpnError = "隧道启动超时：请确认已允许 VPN 配置，并检查节点是否可用"
                        }
                    }
                }
            }
            self.drain()
        }
    }

    // MARK: - Extension optimize state polling

    private func pollOptimizeStateFile() {
        guard let file = SettingsStore.readOptimizeState(), file.generation == generation else { return }
        switch file.phase {
        case "running":
            mutate { s in
                s.isOptimizing = true
                s.optimizeStage = file.optimizeStage
                s.progress = SpeedTestEngine.TestProgress(
                    current: file.progressCurrent,
                    total: file.progressTotal,
                    currentIp: file.progressIp,
                    status: file.progressStatus
                )
            }
        case "done":
            waitingExtensionOptimize = false
            isOptimizingNow = false
            applyExtensionDone(file)
        case "error":
            waitingExtensionOptimize = false
            isOptimizingNow = false
            clearExtensionOptimizeState()
            finishWithError(file.error ?? "本次优选没有找到可用 IP", reason: file.reason, gen: file.generation, wasConnected: true)
        default:
            break
        }
    }

    private func clearExtensionOptimizeState() {
        // 不删除文件（避免与扩展写并发竞争），改为标记 generation 失效即可
    }

    private func applyExtensionDone(_ file: OptimizeStateFile) {
        let prevIp = state.activeIp
        let now = nowMs()
        let reason = file.reason
        mutate { s in
            s.candidatePool = file.candidatePool
            s.rankingNote = file.rankingNote
            if let best = file.activeResult {
                s.activeIp = best.ipAddress
                s.activeResult = best
            }
            s.activeNodeKey = s.selectedNode?.stableKey ?? s.activeNodeKey
            s.lastOptimizeAt = now
            s.isOptimizing = false
            s.optimizeStage = ""
            s.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "优选完成")
            s.vpnStatus = .connected
            s.activeSince = s.activeSince == 0 ? now : s.activeSince
            s.nextAutoOptimizeAt = nextAutoOptimizeAt(now: now, periodicIntervalMs: s.periodicIntervalMs, keepConnection: s.keepConnection)
            s.vpnError = nil
        }
        persistActive()
        if let best = file.activeResult {
            let changed = reason == .first || prevIp != best.ipAddress || prevIp.isEmpty
            if changed { recordSwitch(reason: reason, fromIp: prevIp, result: best) }
        }
        if let note = file.rankingNote { toast(note) }
        drain()
    }

    // MARK: - Tunnel status

    private func handleTunnelStatus(_ status: NEVPNStatus) {
        switch status {
        case .connected:
            if expectingStop { return }
            let now = nowMs()
            mutate { s in
                if s.vpnStatus != .connected {
                    s.vpnStatus = .connected
                    s.activeSince = s.activeSince == 0 ? now : s.activeSince
                    s.nextAutoOptimizeAt = nextAutoOptimizeAt(now: now, periodicIntervalMs: s.periodicIntervalMs, keepConnection: s.keepConnection)
                    s.vpnError = nil
                }
            }
        case .disconnected, .invalid:
            if expectingStop { return }
            let s = state
            if s.vpnStatus == .connecting || s.vpnStatus == .optimizing {
                if !s.isOptimizing && s.vpnStatus == .connecting {
                    mutate { st in
                        st.vpnStatus = .disconnected
                        st.vpnError = "隧道启动失败：请确认已允许 VPN 配置，并检查节点与网络"
                    }
                    toast("隧道启动失败：请检查节点与网络")
                }
            } else if s.vpnStatus == .connected {
                // 被系统 / 控制中心 / 其他原因停止
                mutate { st in
                    st.vpnStatus = .disconnected
                    st.activeIp = ""
                    st.activeResult = nil
                    st.activeSince = 0
                    st.nextAutoOptimizeAt = 0
                    st.keepConnection = false
                    st.isOptimizing = false
                    st.optimizeStage = ""
                    st.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "就绪")
                }
                persistActive()
                toast("隧道已断开")
            }
        case .connecting, .reasserting:
            if state.vpnStatus == .disconnected {
                mutate { $0.vpnStatus = .connecting }
            }
        case .disconnecting:
            break
        @unknown default:
            break
        }
    }

    // MARK: - Network switch

    private func handleNetworkChange(_ label: String) {
        let previous = prevNetworkLabel ?? state.networkLabel
        prevNetworkLabel = label
        mutate { $0.networkLabel = label }

        let s = state
        if s.vpnStatus == .connected && previous != label && label != "无网络" && s.autoOnNetworkChange {
            if !s.isOptimizing {
                toast("检测到切网（\(previous) → \(label)），2.5s 后自动优选…")
            }
            networkDebounce?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.enqueue(.network)
            }
            networkDebounce = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
        }
    }

    // MARK: - Apply IP / switch

    @discardableResult
    private func applyIpToTunnel(_ result: SpeedTestResult, reason: SwitchReason) -> Bool {
        if state.vpnStatus == .disconnected { return false }
        guard let node = state.selectedNode else { return false }
        let gen = generation
        let configJSON = SingBoxConfigBuilder.buildConfigJSON(node.withServer(result.ipAddress, newPort: state.port), options: state.settingsSnapshot().routeOptions())
        SettingsStore.writePendingConfig(configJSON)
        waitingExtensionOptimize = false
        if isOptimizingNow {
            localOptimizingCleanup()
            TunnelManager.shared.sendMessage(TunnelMessage(type: TunnelMessageType.cancelOptimize.rawValue)) { _ in }
        }
        TunnelManager.shared.sendMessage(TunnelMessage(type: TunnelMessageType.applyConfig.rawValue)) { [weak self] reply in
            guard let self = self else { return }
            if self.isStale(gen) || self.state.vpnStatus == .disconnected { return }
            if reply?.ok == true {
                let now = self.nowMs()
                let prevIp = self.state.activeIp
                self.mutate { s in
                    s.vpnStatus = .connected
                    s.activeIp = result.ipAddress
                    s.activeResult = result
                    s.activeNodeKey = node.stableKey
                    s.lastOptimizeAt = now
                    s.nextAutoOptimizeAt = nextAutoOptimizeAt(now: now, periodicIntervalMs: s.periodicIntervalMs, keepConnection: s.keepConnection)
                    s.vpnError = nil
                }
                self.persistActive()
                self.recordSwitch(reason: reason, fromIp: prevIp, result: result)
                self.toast("已切换到 \(result.countryFlag) \(result.ipAddress)")
            } else {
                self.toast("切换失败：\(reply?.error ?? "扩展未响应")")
            }
        }
        return true
    }

    private func recordSwitch(reason: SwitchReason, fromIp: String, result: SpeedTestResult) {
        let s = state
        var rec = SwitchRecord()
        rec.timestamp = nowMs()
        rec.reason = reason
        rec.fromIp = fromIp
        rec.toIp = result.ipAddress
        rec.regionCode = result.regionCode
        rec.countryCode = result.countryCode
        rec.countryName = result.countryName
        rec.countryFlag = result.countryFlag
        rec.latencyMs = result.avgLatency
        rec.downloadSpeed = result.downloadSpeed
        rec.packetLoss = result.packetLoss
        rec.nodeRemark = s.selectedNode?.remark ?? ""
        rec.networkLabel = s.networkLabel
        rec.targetCountryLabel = s.targetCountryOption.displayLabel
        rec.realLatencyMs = result.realLatencyMs
        rec.realSpeedMBps = result.realSpeedMBps
        rec.probeMode = result.probeMode
        mutate { st in
            st.switchHistory = Array(([rec] + st.switchHistory).prefix(300))
        }
        SettingsStore.saveHistory(state.switchHistory)
    }

    func clearHistory() {
        mutate { $0.switchHistory = [] }
        SettingsStore.saveHistory([])
        toast("已清空切换记录")
    }

    func deleteHistoryRecord(_ id: String) {
        mutate { $0.switchHistory = $0.switchHistory.filter { $0.id != id } }
        SettingsStore.saveHistory(state.switchHistory)
    }

    // MARK: - Favorites

    private func currentNetworkEnv() -> (type: String, carrier: String) {
        let rawLabel = NetworkMonitor.shared.label
        let netType = FavoriteIpRecord.normalizeNetworkType(rawLabel)
        let carrier = CarrierInfo.currentName()
        return (netType, carrier)
    }

    func isFavorited(ip: String, port: Int? = nil) -> Bool {
        let p = port ?? state.port
        return FavoriteListOps.contains(state.favoriteIps, ip: ip, port: p)
    }

    func toggleFavoriteCurrent() {
        let s = state
        guard let result = s.activeResult, !s.activeIp.isEmpty else {
            toast("当前没有可收藏的 IP")
            return
        }
        toggleFavorite(result)
    }

    func toggleFavorite(_ result: SpeedTestResult) {
        let port = state.port
        if let existing = state.favoriteIps.first(where: { $0.ip == result.ipAddress && $0.port == port }) {
            removeFavorite(existing.id)
            return
        }
        let env = currentNetworkEnv()
        var rec = FavoriteIpRecord(ip: result.ipAddress, port: port)
        rec.regionCode = result.regionCode
        rec.countryCode = result.countryCode
        rec.avgLatencyMs = result.effectiveLatencyMs
        rec.downloadSpeedMBps = result.effectiveSpeedMBps
        rec.packetLoss = result.packetLoss
        rec.score = IpRanker.score(result)
        rec.probeTargetName = result.probeTargetName
        rec.networkType = env.type
        rec.carrierName = env.carrier
        rec.savedAtEpochMs = nowMs()
        mutate { $0.favoriteIps = FavoriteListOps.add($0.favoriteIps, rec) }
        SettingsStore.saveFavorites(state.favoriteIps)
        toast("已收藏 \(rec.ip)（\(rec.envLabel)）")
    }

    func toggleFavoriteRecord(_ record: SwitchRecord) {
        let port = state.port
        if let existing = state.favoriteIps.first(where: { $0.ip == record.toIp && $0.port == port }) {
            removeFavorite(existing.id)
            return
        }
        if record.toIp.isEmpty {
            toast("这条记录没有 IP")
            return
        }
        let env = currentNetworkEnv()
        let histType = FavoriteIpRecord.normalizeNetworkType(record.networkLabel)
        let carrier = (histType == env.type) ? env.carrier : ""
        let targetName: String
        if record.isRealMeasured {
            targetName = ProbeModes.targetOf(record.probeMode)?.displayName ?? ProbeTarget.google.displayName
        } else {
            targetName = FavoriteIpRecord.probeTargetCF
        }
        var rec = FavoriteIpRecord(ip: record.toIp, port: port)
        rec.regionCode = record.regionCode
        rec.countryCode = record.countryCode
        rec.avgLatencyMs = record.displayLatencyMs
        rec.downloadSpeedMBps = record.displaySpeedMBps
        rec.packetLoss = record.packetLoss
        rec.score = IpRanker.scoreOf(downloadSpeedMBps: record.displaySpeedMBps, avgLatencyMs: record.displayLatencyMs, packetLossPercent: record.packetLoss)
        rec.probeTargetName = targetName
        rec.networkType = histType
        rec.carrierName = carrier
        rec.savedAtEpochMs = nowMs()
        mutate { $0.favoriteIps = FavoriteListOps.add($0.favoriteIps, rec) }
        SettingsStore.saveFavorites(state.favoriteIps)
        toast("已收藏 \(rec.ip)（\(rec.envLabel)）")
    }

    func removeFavorite(_ id: String) {
        let target = state.favoriteIps.first(where: { $0.id == id })
        mutate { $0.favoriteIps = FavoriteListOps.remove($0.favoriteIps, id: id) }
        SettingsStore.saveFavorites(state.favoriteIps)
        if let target = target { toast("已取消收藏 \(target.ip)") }
    }

    func clearFavorites() {
        if state.favoriteIps.isEmpty { return }
        mutate { $0.favoriteIps = [] }
        SettingsStore.saveFavorites([])
        toast("已清空收藏")
    }

    /// 收藏夹「一键使用」：用当前节点 + 当前端口直连该收藏 IP。
    func connectOrSwitchToFavorite(_ fav: FavoriteIpRecord) {
        let s = state
        guard let node = s.selectedNode else {
            toast("请先拉取订阅节点")
            return
        }
        let result = fav.toSpeedTestResult()
        if s.vpnStatus == .connected {
            if s.activeIp == fav.ip {
                toast("已经是当前 IP")
                return
            }
            _ = applyIpToTunnel(result, reason: .manual)
            return
        }
        invalidateForManualSwitch()
        networkDebounce?.cancel()
        localOptimizer?.cancel()
        localOptimizer = nil
        localOptimizingCleanup()
        waitingExtensionOptimize = false

        let port = s.port
        let configJSON = SingBoxConfigBuilder.buildConfigJSON(node.withServer(fav.ip, newPort: port), options: s.settingsSnapshot().routeOptions())
        mutate { st in
            st.vpnStatus = .connecting
            st.activeIp = fav.ip
            st.activeResult = result
            st.activeNodeKey = node.stableKey
            st.activeSince = 0
            st.isOptimizing = false
            st.optimizeStage = ""
            st.vpnError = nil
            st.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "就绪")
            st.lastOptimizeAt = nowMs()
        }
        persistActive()
        SettingsStore.writePendingConfig(configJSON)
        TunnelManager.shared.startTunnel { [weak self] error in
            guard let self = self else { return }
            if let error = error {
                self.mutate { st in st.vpnStatus = .disconnected; st.vpnError = error.localizedDescription }
                self.toast("连接失败：\(error.localizedDescription)")
            }
        }
        recordSwitch(reason: .manual, fromIp: "", result: result)
        toast("正在连接收藏 IP \(fav.countryFlag) \(fav.ip)…")
    }

    // MARK: - Settings setters

    private func persistAndMaybeReapply(_ persist: Bool = true, reapply: Bool = false) {
        SettingsStore.saveSettings(state)
        if reapply { scheduleConfigReapply() }
    }

    func setIpMode(_ mode: IPMode) {
        if state.ipMode == mode { return }
        mutate { $0.ipMode = mode }
        persistAndMaybeReapply()
    }

    func setTargetCountryCode(_ code: String) {
        let normalized = code.trimmingCharacters(in: .whitespaces).isEmpty ? CountryFilterOption.anyCode : code.trimmingCharacters(in: .whitespaces).uppercased()
        if state.targetCountryCode == normalized { return }
        mutate { $0.targetCountryCode = normalized }
        persistAndMaybeReapply()
    }

    func setPeriodicEnabled(_ enabled: Bool) {
        mutate { $0.periodicEnabled = enabled }
        persistAndMaybeReapply()
    }

    func setAutoOptimizeMinutes(_ minutes: Int) {
        let v = SettingsStore.clampInt(minutes, 0, 1440)
        mutate { $0.autoOptimizeMinutes = v }
        persistAndMaybeReapply()
    }

    func setAutoOnNetworkChange(_ enabled: Bool) {
        mutate { $0.autoOnNetworkChange = enabled }
        persistAndMaybeReapply()
    }

    func setRoutingPreset(_ preset: RoutingPreset) {
        mutate { $0.routingPreset = preset }
        persistAndMaybeReapply(reapply: true)
    }

    func setCustomDirectRules(_ text: String) {
        mutate { $0.customDirectRules = text }
        persistAndMaybeReapply(reapply: true)
    }

    func setCustomProxyRules(_ text: String) {
        mutate { $0.customProxyRules = text }
        persistAndMaybeReapply(reapply: true)
    }

    func setTestCount(_ value: Int) {
        mutate { $0.testCount = SettingsStore.clampInt(value, 1, 2000) }
        persistAndMaybeReapply()
    }

    func setPingCount(_ value: Int) {
        mutate { $0.pingCount = SettingsStore.clampInt(value, 1, 10) }
        persistAndMaybeReapply()
    }

    func setMaxConcurrentPings(_ value: Int) {
        mutate { $0.maxConcurrentPings = SettingsStore.clampInt(value, 1, 64) }
        persistAndMaybeReapply()
    }

    func setEnableDownloadTest(_ enabled: Bool) {
        mutate { $0.enableDownloadTest = enabled }
        persistAndMaybeReapply()
    }

    func setDownloadTestCount(_ value: Int) {
        mutate { $0.downloadTestCount = SettingsStore.clampInt(value, 1, 50) }
        persistAndMaybeReapply()
    }

    func setDownloadDuration(_ value: Int) {
        mutate { $0.downloadDuration = SettingsStore.clampInt(value, 1, 30) }
        persistAndMaybeReapply()
    }

    func setSpeedLimit(_ value: Double) {
        mutate { $0.speedLimit = max(0, value) }
        persistAndMaybeReapply()
    }

    func setLatencyLimit(_ value: Double) {
        mutate { $0.latencyLimit = max(0, value) }
        persistAndMaybeReapply()
    }

    func setRealProbeEnabled(_ enabled: Bool) {
        mutate { $0.realProbeEnabled = enabled }
        persistAndMaybeReapply()
    }

    func setProbeTarget(_ target: ProbeTarget) {
        let changed = state.probeTarget != target
        mutate { s in
            s.probeTarget = target
            // 切换测速服务后旧的「实测/回退」提示不再适用，清掉避免残留误导
            if changed { s.rankingNote = nil }
        }
        persistAndMaybeReapply()
    }

    func setPortMode(_ mode: PortMode) {
        var port = state.port
        if let fixed = mode.fixedPort { port = fixed }
        let oldPort = state.port
        mutate { $0.portMode = mode; $0.port = port }
        persistAndMaybeReapply(reapply: oldPort != port)
    }

    func setCustomPort(_ value: Int) {
        let port = SettingsStore.clampInt(value, 1, 65535)
        let oldPort = state.port
        mutate { $0.port = port; if $0.portMode != .custom && PortMode.fromPort(port) != $0.portMode { $0.portMode = PortMode.fromPort(port) } }
        persistAndMaybeReapply(reapply: oldPort != port)
    }

    func setTunStack(_ stack: TunStack) {
        mutate { $0.tunStack = stack }
        persistAndMaybeReapply(reapply: true)
    }

    func setRemoteDnsMode(_ mode: RemoteDnsMode) {
        mutate { $0.remoteDnsMode = mode }
        persistAndMaybeReapply(reapply: true)
    }

    func setUseFakeIp(_ enabled: Bool) {
        mutate { $0.useFakeIp = enabled }
        persistAndMaybeReapply(reapply: true)
    }

    func resetDefaults() {
        let d = AppState()
        mutate { s in
            s.ipMode = d.ipMode
            s.targetCountryCode = d.targetCountryCode
            s.periodicEnabled = d.periodicEnabled
            s.autoOptimizeMinutes = d.autoOptimizeMinutes
            s.autoOnNetworkChange = d.autoOnNetworkChange
            s.routingPreset = d.routingPreset
            s.customDirectRules = d.customDirectRules
            s.customProxyRules = d.customProxyRules
            s.testCount = d.testCount
            s.pingCount = d.pingCount
            s.maxConcurrentPings = d.maxConcurrentPings
            s.enableDownloadTest = d.enableDownloadTest
            s.downloadTestCount = d.downloadTestCount
            s.downloadDuration = d.downloadDuration
            s.speedLimit = d.speedLimit
            s.latencyLimit = d.latencyLimit
            s.realProbeEnabled = d.realProbeEnabled
            s.probeTarget = d.probeTarget
            s.portMode = d.portMode
            s.port = d.port
            s.tunStack = d.tunStack
            s.remoteDnsMode = d.remoteDnsMode
            s.useFakeIp = d.useFakeIp
        }
        SettingsStore.saveSettings(state)
        scheduleConfigReapply()
        toast("已恢复默认设置")
    }

    private func scheduleConfigReapply() {
        guard state.vpnStatus == .connected else { return }
        reapplyWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reapplyConfigIfConnected()
        }
        reapplyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// 已连接时把新的分流 / 端口 / DNS / 栈 设置热重载进隧道（保持当前 IP）
    func reapplyConfigIfConnected() {
        guard state.vpnStatus == .connected, let node = state.selectedNode, !state.activeIp.isEmpty else { return }
        let configJSON = SingBoxConfigBuilder.buildConfigJSON(node.withServer(state.activeIp, newPort: state.port), options: state.settingsSnapshot().routeOptions())
        SettingsStore.writePendingConfig(configJSON)
        TunnelManager.shared.sendMessage(TunnelMessage(type: TunnelMessageType.applyConfig.rawValue)) { [weak self] reply in
            if reply?.ok == false {
                self?.toast("配置应用失败：\(reply?.error ?? "扩展未响应")")
            }
        }
    }

    /// 当前生效配置的脱敏摘要（设置页「内核与排查」展示）
    func currentConfigSummary() -> String {
        guard let node = state.selectedNode else { return "尚未选择节点" }
        let ip = state.activeIp.isEmpty ? node.server : state.activeIp
        let configJSON = SingBoxConfigBuilder.buildConfigJSON(node.withServer(ip, newPort: state.port), options: state.settingsSnapshot().routeOptions())
        var summary = SingBoxConfigBuilder.summarizeRedacted(configJSON)
        summary += "\n\n── 完整配置（已脱敏）──\n" + SingBoxConfigBuilder.redactConfigJSON(configJSON)
        return summary
    }

    // MARK: - Toast

    func toast(_ message: String) {
        onMain { [weak self] in
            guard let self = self else { return }
            self.mutate { s in
                s.toastMessage = message
                s.toastId += 1
            }
            let currentId = self.state.toastId
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { [weak self] in
                guard let self = self else { return }
                if self.state.toastId == currentId {
                    self.mutate { $0.toastMessage = nil }
                }
            }
        }
    }
}
