import Foundation
import Combine

/// CFNew 优选 · macOS 核心状态与业务逻辑。
///
/// 与 iOS 版（NEPacketTunnelProvider + Libbox）不同，macOS 直接内置官方 `sing-box` 可执行文件作为子进程：
/// - **系统代理模式（默认，免密）**：`sing-box run -c main-config.json` 只监听 127.0.0.1:20808 的 mixed 入站，
///   再用 `networksetup` 把系统 HTTP / HTTPS / SOCKS 代理指过去；断开 / 退出自动恢复原代理设置。
/// - **TUN 模式（可选）**：`osascript` 管理员权限启动 TUN 进程（auto_route 接管全部流量）。
/// - **Stage-2 真·实测**：每次都起一个临时 headless sing-box 探测进程（127.0.0.1:21000+），与主进程互不干扰。
///
/// ObservableObject 约定：`objectWillChange.send()` 必须在值变更**之前**发出（`mutate` 内先 send 再改）。
final class AppStore: ObservableObject {

    static let shared = AppStore()

    private(set) var state = AppState()

    // MARK: - Internal state

    private var generation = 0
    private var isOptimizingNow = false
    private var abortedByNewer = false
    private var localOptimizer: Optimizer?
    private var pendingRequests: [(reason: SwitchReason, generation: Int)] = []
    private var networkDebounce: DispatchWorkItem?
    private var reapplyWork: DispatchWorkItem?
    private var timer: Timer?
    private var prevNetworkLabel: String?
    private var started = false

    /// 当前真正跑在主进程里的配置（用于失败回滚 / 判断是否需要重启）
    private var appliedConfigJSON: String?
    private let mainProcess = SingBoxProcess(flavor: "main")

    private let httpClient: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        // 拉订阅永远直连物理网络，不走系统代理（避免已连接时自己绕一圈）
        config.connectionProxyDictionary = [:]
        return URLSession(configuration: config)
    }()

    // MARK: - Init

    init() {
        mutate { state in
            SettingsStore.applyStoredSettings(to: &state)
            SettingsStore.restoreLastActive(into: &state)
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

        mainProcess.onUnexpectedExit = { [weak self] tail in
            DispatchQueue.main.async { self?.handleMainProcessExit(tail) }
        }

        NetworkMonitor.shared.onChange = { [weak self] label in
            self?.handleNetworkChange(label)
        }
        NetworkMonitor.shared.onInterfaceChange = { [weak self] interfaceName in
            self?.handleInterfaceChange(interfaceName)
        }
        NetworkMonitor.shared.start()

        // 上次异常退出遗留的系统代理：恢复原设置
        DispatchQueue.global(qos: .utility).async { [weak self] in
            TunController.shared.cleanupLeftoverSync()
            let restored = SystemProxyManager.shared.restoreLeftoverIfNeeded()
            if restored {
                self?.onMain { self?.toast("已恢复上次异常退出遗留的系统代理设置") }
            }
        }

        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        let s = state
        if s.vpnStatus == .connected {
            let now = nowMs()
            if s.isPeriodicOptimizationDue(now) {
                let next = nextAutoOptimizeAt(now: now, periodicIntervalMs: s.periodicIntervalMs, keepConnection: s.keepConnection)
                mutate { $0.nextAutoOptimizeAt = next }
                enqueue(.periodic)
            }
        }
    }

    private func persistActive() {
        SettingsStore.persistActiveState(from: state)
    }

    // MARK: - App lifecycle

    /// 退出 App 前同步清理：取消优选 → 停主进程 → 恢复系统代理 → 停 TUN
    func shutdown() {
        generation += 1
        networkDebounce?.cancel()
        reapplyWork?.cancel()
        localOptimizer?.cancel()
        localOptimizer = nil
        isOptimizingNow = false
        mainProcess.stop()
        SystemProxyManager.shared.restoreAll()
        if state.runMode == .tun || TunController.shared.isAlive() || TunController.readSavedPID() > 0 {
            TunController.shared.stop()
        }
        appliedConfigJSON = nil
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
        isOptimizingNow = false
        appliedConfigJSON = nil
        let wasTun = state.runMode == .tun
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
        DispatchQueue.global(qos: .userInitiated).async {
            self.mainProcess.stop()
            SystemProxyManager.shared.restoreAll()
            if wasTun || TunController.shared.isAlive() || TunController.readSavedPID() > 0 {
                TunController.shared.stop()
            }
        }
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
        _ = applyIpToProxy(result, reason: .manual)
    }

    // MARK: - Optimize scheduling

    private func invalidateForDisconnect() {
        generation += 1
    }

    private func invalidateForManualSwitch() {
        generation += 1
        if isOptimizingNow {
            abortedByNewer = true
            localOptimizer?.cancel()
        }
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
                localOptimizer = nil
                isOptimizingNow = false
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
            realProbeEnabled: state.probeTarget.usesStage2Probe && state.realProbeEnabled,
            probeTarget: state.probeTarget,
            realProbeTopN: RealProbeSpec.topN
        )
    }

    private func handleOptimize(_ reason: SwitchReason, _ gen: Int) {
        if isStale(gen) { drain(); return }
        if state.isBlockedByKeepConnection(reason) { drain(); return }
        abortedByNewer = false
        isOptimizingNow = true
        let wasConnected = state.vpnStatus == .connected
        guard let baseNode = state.selectedNode else {
            isOptimizingNow = false
            finishWithError("未选择节点，请重新拉取订阅", reason: reason, gen: gen, wasConnected: wasConnected)
            return
        }
        let config = currentOptimizeConfig()

        mutate { s in
            s.isOptimizing = true
            s.optimizeStage = reason.label
            s.vpnError = nil
            if !wasConnected { s.vpnStatus = .optimizing }
            s.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "准备优选…")
        }

        // Stage-1 直连测速（连接绑定物理网卡，绕开 TUN / 系统代理）
        // Stage-2 真·实测：临时 headless sing-box 探测进程（127.0.0.1:21000+ mixed 入站 → 候选出站）
        let portNode = baseNode.withServer(baseNode.server, newPort: config.port)
        let optimizer = Optimizer(probeServerProvider: { [weak self] in
            // ☁️ Cloudflare 默认 / 双阶段实测关闭 → 不启动临时 sing-box 探测进程
            guard let self = self, self.state.probeTarget.usesStage2Probe, self.state.realProbeEnabled else { return nil }
            return ProbeProcessServer(node: portNode)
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
                    self.finishLocalOptimize(outcome, reason: reason, gen: gen, wasConnected: wasConnected)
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

    private func finishLocalOptimize(_ outcome: OptimizeOutcome, reason: SwitchReason, gen: Int, wasConnected: Bool) {
        if isStale(gen) {
            isOptimizingNow = false
            drain()
            return
        }
        if outcome.cancelled {
            isOptimizingNow = false
            mutate { s in
                s.isOptimizing = false
                s.optimizeStage = ""
                s.progress = SpeedTestEngine.TestProgress(current: 0, total: 0, currentIp: "", status: "就绪")
                if s.vpnStatus == .optimizing { s.vpnStatus = .disconnected }
            }
            drain()
            return
        }
        if let error = outcome.error {
            isOptimizingNow = false
            finishWithError(error, reason: reason, gen: gen, wasConnected: wasConnected)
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
            finishWithError(message, reason: reason, gen: gen, wasConnected: wasConnected)
            return
        }

        let ranked = IpRanker.sort(filtered)
        let pool = Array(ranked.prefix(9))
        guard let best = ranked.first, let node = state.selectedNode else {
            isOptimizingNow = false
            finishWithError("未选择节点，请重新拉取订阅", reason: reason, gen: gen, wasConnected: wasConnected)
            return
        }
        let rankingNote: String?
        if s.probeTarget.usesStage2Probe && IpRanker.isRealProbeFallback(ranked) {
            rankingNote = s.probeTarget.fallbackNotice
        } else if IpRanker.isLatencyFallback(ranked) {
            rankingNote = IpRanker.fallbackNotice(downloadTestEnabled: s.enableDownloadTest)
        } else {
            rankingNote = nil
        }

        let snapshot = s.settingsSnapshot()
        let configJSON = snapshot.buildConfigJSON(node: node.withServer(best.ipAddress, newPort: s.port))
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
            st.vpnStatus = wasConnected ? .connected : .connecting
            st.vpnError = nil
        }
        persistActive()
        if let note = rankingNote { toast(note) }
        let changed = reason == .first || prevIp != best.ipAddress || prevIp.isEmpty
        if changed { recordSwitch(reason: reason, fromIp: prevIp, result: best) }

        // 已连接且配置没变（比如定时优选还是同一个最优 IP）：无需重启进程
        if wasConnected, appliedConfigJSON == configJSON {
            isOptimizingNow = false
            let now = nowMs()
            mutate { st in
                st.nextAutoOptimizeAt = nextAutoOptimizeAt(now: now, periodicIntervalMs: st.periodicIntervalMs, keepConnection: st.keepConnection)
            }
            drain()
            return
        }

        let fallback = wasConnected ? appliedConfigJSON : nil
        startOrReloadProxy(configJSON: configJSON, fallbackConfig: fallback) { [weak self] error, rolledBack in
            guard let self = self else { return }
            self.isOptimizingNow = false
            if let error = error {
                if rolledBack {
                    self.mutate { st in st.vpnStatus = .connected; st.vpnError = nil }
                    self.toast("新配置应用失败，已保持原连接（\(error)）")
                } else {
                    self.mutate { st in
                        st.vpnStatus = .disconnected
                        st.vpnError = "代理启动失败：\(error)"
                    }
                    self.toast("代理启动失败：\(error)")
                }
                self.drain()
                return
            }
            self.appliedConfigJSON = configJSON
            let now = self.nowMs()
            self.mutate { st in
                st.vpnStatus = .connected
                st.activeSince = st.activeSince == 0 ? now : st.activeSince
                st.nextAutoOptimizeAt = nextAutoOptimizeAt(now: now, periodicIntervalMs: st.periodicIntervalMs, keepConnection: st.keepConnection)
                st.vpnError = nil
            }
            self.drain()
        }
    }

    // MARK: - 代理进程（系统代理 / TUN）

    /// 启动或重载代理。失败且提供了 fallbackConfig 时自动回滚到旧配置。
    /// completion(error, rolledBack)：error == nil 表示成功；error != nil && rolledBack 表示已回滚到旧配置。
    private func startOrReloadProxy(configJSON: String, fallbackConfig: String?, completion: @escaping (_ error: String?, _ rolledBack: Bool) -> Void) {
        let mode = state.runMode
        let port = state.proxyPort
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let primaryError = self.startProxyProcess(configJSON: configJSON, mode: mode, port: port)
            if let primaryError = primaryError {
                if let fallback = fallbackConfig, fallback != configJSON {
                    let retryError = self.startProxyProcess(configJSON: fallback, mode: mode, port: port)
                    self.onMain { completion(primaryError, retryError == nil) }
                } else {
                    self.onMain { completion(primaryError, false) }
                }
                return
            }
            self.onMain { completion(nil, false) }
        }
    }

    /// 同步执行一次代理启动（在后台线程调用）。成功返回 nil，失败返回错误文案。
    private func startProxyProcess(configJSON: String, mode: RunMode, port: Int) -> String? {
        if mode == .systemProxy {
            // 若之前是 TUN 模式：先停掉 TUN 进程（会要求一次管理员授权）
            if TunController.shared.isAlive() || TunController.readSavedPID() > 0 {
                TunController.shared.stop()
            }
            let ok = mainProcess.start(configJSON: configJSON, waitPorts: [port], timeout: 8.0)
            if !ok {
                return mainProcess.lastError.isEmpty ? "sing-box 子进程启动失败" : mainProcess.lastError
            }
            let applied = SystemProxyManager.shared.apply(port: port, interfaceName: NetworkMonitor.shared.interfaceName)
            if case .failure(let err) = applied {
                mainProcess.stop()
                return err.message
            }
            return nil
        }
        // TUN 模式：先停掉本地代理子进程并恢复系统代理，再写 tun-config.json → osascript 管理员权限启动
        mainProcess.stop()
        SystemProxyManager.shared.restoreAll()
        guard let url = SettingsStore.writeConfig(configJSON, flavor: "tun") else {
            return "无法写入 TUN 配置"
        }
        switch TunController.shared.start(configURL: url) {
        case .failure(let failure): return failure.message
        case .success: return nil
        }
    }

    private func handleMainProcessExit(_ tail: String) {
        guard state.runMode == .systemProxy, !isOptimizingNow else { return }
        guard state.vpnStatus == .connected || state.vpnStatus == .connecting else { return }
        appliedConfigJSON = nil
        mutate { s in
            s.vpnStatus = .disconnected
            s.activeIp = ""
            s.activeResult = nil
            s.activeSince = 0
            s.nextAutoOptimizeAt = 0
            s.keepConnection = false
            s.isOptimizing = false
            s.optimizeStage = ""
            s.vpnError = "sing-box 代理进程意外退出\(tail.isEmpty ? "" : "：\(tail)")"
        }
        persistActive()
        DispatchQueue.global(qos: .utility).async {
            SystemProxyManager.shared.restoreAll()
        }
        toast("代理进程意外退出，已断开并恢复系统代理")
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

    /// 物理接口变化（如 Wi-Fi en0 ↔ USB 网卡 en5）：系统代理模式下把代理重新应用到新的网络服务
    private func handleInterfaceChange(_ interfaceName: String) {
        guard state.vpnStatus == .connected, state.runMode == .systemProxy else { return }
        let port = state.proxyPort
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = SystemProxyManager.shared.apply(port: port, interfaceName: interfaceName)
            if case .failure(let err) = result {
                self?.onMain { self?.toast("切网后设置系统代理失败：\(err.message)") }
            }
        }
    }

    // MARK: - Apply IP / switch

    @discardableResult
    private func applyIpToProxy(_ result: SpeedTestResult, reason: SwitchReason) -> Bool {
        guard state.vpnStatus == .connected || state.vpnStatus == .connecting else { return false }
        guard let node = state.selectedNode else { return false }
        let gen = generation
        if isOptimizingNow {
            localOptimizer?.cancel()
            localOptimizer = nil
            isOptimizingNow = false
            mutate { $0.isOptimizing = false; $0.optimizeStage = "" }
        }
        let snapshot = state.settingsSnapshot()
        let configJSON = snapshot.buildConfigJSON(node: node.withServer(result.ipAddress, newPort: state.port))
        let prevIp = state.activeIp
        let previousConfig = appliedConfigJSON
        let now = nowMs()
        mutate { s in
            s.activeIp = result.ipAddress
            s.activeResult = result
            s.activeNodeKey = node.stableKey
            s.lastOptimizeAt = now
            s.vpnError = nil
        }
        startOrReloadProxy(configJSON: configJSON, fallbackConfig: previousConfig) { [weak self] error, rolledBack in
            guard let self = self, !self.isStale(gen) else { return }
            if let error = error {
                if !rolledBack {
                    self.mutate { s in
                        s.vpnStatus = .disconnected
                        s.vpnError = "切换失败：\(error)"
                    }
                }
                self.toast(rolledBack ? "切换失败，已保持原连接（\(error)）" : "切换失败：\(error)")
                return
            }
            self.appliedConfigJSON = configJSON
            self.mutate { s in
                s.vpnStatus = .connected
                s.nextAutoOptimizeAt = nextAutoOptimizeAt(now: self.nowMs(), periodicIntervalMs: s.periodicIntervalMs, keepConnection: s.keepConnection)
                s.vpnError = nil
            }
            self.persistActive()
            self.recordSwitch(reason: reason, fromIp: prevIp, result: result)
            self.toast("已切换到 \(result.countryFlag) \(result.ipAddress)")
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
        // macOS 不读取运营商（无 CoreTelephony），保持空串
        return (netType, "")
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
        rec.carrierName = ""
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
            _ = applyIpToProxy(result, reason: .manual)
            return
        }
        invalidateForManualSwitch()
        networkDebounce?.cancel()
        localOptimizer?.cancel()
        localOptimizer = nil
        isOptimizingNow = false

        let port = s.port
        let snapshot = s.settingsSnapshot()
        let configJSON = snapshot.buildConfigJSON(node: node.withServer(fav.ip, newPort: port))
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
        recordSwitch(reason: .manual, fromIp: "", result: result)
        startOrReloadProxy(configJSON: configJSON, fallbackConfig: nil) { [weak self] error, _ in
            guard let self = self else { return }
            if let error = error {
                self.mutate { st in
                    st.vpnStatus = .disconnected
                    st.vpnError = error
                }
                self.toast("连接失败：\(error)")
                return
            }
            self.appliedConfigJSON = configJSON
            let now = self.nowMs()
            self.mutate { st in
                st.vpnStatus = .connected
                st.activeSince = now
                st.nextAutoOptimizeAt = nextAutoOptimizeAt(now: now, periodicIntervalMs: st.periodicIntervalMs, keepConnection: st.keepConnection)
            }
        }
        toast("正在连接收藏 IP \(fav.countryFlag) \(fav.ip)…")
    }

    // MARK: - Settings setters

    private func persistAndMaybeReapply(_ reapply: Bool = false) {
        SettingsStore.saveSettings(state)
        if reapply { scheduleConfigReapply() }
    }

    func setRunMode(_ mode: RunMode) {
        if state.runMode == mode { return }
        let wasConnected = state.vpnStatus == .connected
        mutate { $0.runMode = mode }
        SettingsStore.saveSettings(state)
        if wasConnected {
            toast("已切换到「\(mode.shortLabel)」，正在重新应用…")
            // 按新模式重载（startProxyProcess 内会清理旧模式的系统代理 / 本地子进程）
            scheduleConfigReapply()
        }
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
        persistAndMaybeReapply(true)
    }

    func setCustomDirectRules(_ text: String) {
        mutate { $0.customDirectRules = text }
        persistAndMaybeReapply(true)
    }

    func setCustomProxyRules(_ text: String) {
        mutate { $0.customProxyRules = text }
        persistAndMaybeReapply(true)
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
        // ☁️ Cloudflare 默认不跑 Stage-2；选具体服务时 setProbeTarget 会自动开启
        if state.probeTarget == .cloudflare {
            mutate { $0.realProbeEnabled = false }
            persistAndMaybeReapply()
            return
        }
        mutate { $0.realProbeEnabled = enabled }
        persistAndMaybeReapply()
    }

    func setProbeTarget(_ target: ProbeTarget) {
        mutate { s in
            s.probeTarget = target
            // 选 6 个具体服务 → 自动开启双阶段真·实测；选「☁️ Cloudflare 默认」→ 只测 CF 直连（跳过 Stage-2）
            s.realProbeEnabled = target.usesStage2Probe
        }
        persistAndMaybeReapply()
    }

    func setPortMode(_ mode: PortMode) {
        var port = state.port
        if let fixed = mode.fixedPort { port = fixed }
        let oldPort = state.port
        mutate { $0.portMode = mode; $0.port = port }
        persistAndMaybeReapply(oldPort != port)
    }

    func setCustomPort(_ value: Int) {
        let port = SettingsStore.clampInt(value, 1, 65535)
        let oldPort = state.port
        mutate { $0.port = port; if $0.portMode != .custom && PortMode.fromPort(port) != $0.portMode { $0.portMode = PortMode.fromPort(port) } }
        persistAndMaybeReapply(oldPort != port)
    }

    func setTunStack(_ stack: TunStack) {
        mutate { $0.tunStack = stack }
        persistAndMaybeReapply(true)
    }

    func setRemoteDnsMode(_ mode: RemoteDnsMode) {
        mutate { $0.remoteDnsMode = mode }
        persistAndMaybeReapply(true)
    }

    func setUseFakeIp(_ enabled: Bool) {
        mutate { $0.useFakeIp = enabled }
        persistAndMaybeReapply(true)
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
            s.runMode = d.runMode
            s.proxyPort = d.proxyPort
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

    /// 已连接时把新的分流 / 端口 / DNS / 栈 / 运行模式 设置应用到代理（保持当前 IP）
    func reapplyConfigIfConnected() {
        guard state.vpnStatus == .connected, let node = state.selectedNode, !state.activeIp.isEmpty else { return }
        if isOptimizingNow { return }
        let configJSON = state.settingsSnapshot().buildConfigJSON(node: node.withServer(state.activeIp, newPort: state.port))
        let previous = appliedConfigJSON
        startOrReloadProxy(configJSON: configJSON, fallbackConfig: previous) { [weak self] error, rolledBack in
            guard let self = self else { return }
            if let error = error {
                self.toast(rolledBack ? "配置应用失败，已保持原连接（\(error)）" : "配置应用失败：\(error)")
            } else {
                self.appliedConfigJSON = configJSON
            }
        }
    }

    /// 当前生效配置的脱敏摘要（设置页「内核与排查」展示）
    func currentConfigSummary() -> String {
        guard let node = state.selectedNode else { return "尚未选择节点" }
        let ip = state.activeIp.isEmpty ? node.server : state.activeIp
        let configJSON = state.settingsSnapshot().buildConfigJSON(node: node.withServer(ip, newPort: state.port))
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
