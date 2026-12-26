import Foundation

/// Stage-2 真·实测用的「临时 headless sing-box 探测进程」：
/// 启动一个独立的 sing-box 子进程（无 TUN），只监听 127.0.0.1:21000+ 的 mixed 入站 → 各候选 CF IP 出站。
/// 与主代理进程互不干扰；TUN 模式下探测进程的出站通过 `auto_detect_interface` 绑定物理网卡，避免被主 TUN 接管。
final class ProbeProcessServer: ProbePortServer {

    private let node: CfNewNode
    private let process = SingBoxProcess(flavor: "probe")
    private let lock = NSLock()

    init(node: CfNewNode) {
        self.node = node
    }

    func start(candidates: [String], ports: [Int]) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !candidates.isEmpty, candidates.count == ports.count else { return false }
        let overlay = SingBoxConfigBuilder.ProbeOverlay(candidates: candidates, ports: ports)
        let config = SingBoxConfigBuilder.buildStandaloneProbeConfig(node, probe: overlay)
        let json = SingBoxConfigBuilder.jsonString(config)
        return process.start(configJSON: json, waitPorts: ports, timeout: 5.0)
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        process.stop()
    }
}
