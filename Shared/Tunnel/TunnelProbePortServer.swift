import Foundation
import Libbox

/// 隧道已连接时的 Stage-2 探测入口：把「主配置 + 8 个候选的 mixed 探测入站」热重载进当前隧道
/// （sing-box 的 `startOrReloadService` 热重载不会断开 NEPacketTunnel 会话），
/// 探测结束后再热重载回干净的主配置。
final class TunnelProbePortServer: ProbePortServer {

    private let commandServer: LibboxCommandServer
    private let node: CfNewNode
    private let routeOptions: SingBoxConfigBuilder.RouteOptions
    private let lock = NSLock()
    private var active = false

    init(commandServer: LibboxCommandServer, node: CfNewNode, routeOptions: SingBoxConfigBuilder.RouteOptions) {
        self.commandServer = commandServer
        self.node = node
        self.routeOptions = routeOptions
    }

    private func reload(_ json: String) -> Bool {
        do {
            let override = LibboxOverrideOptions()
            try commandServer.startOrReloadService(json, options: override)
            return true
        } catch {
            return false
        }
    }

    func start(candidates: [String], ports: [Int]) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !candidates.isEmpty, candidates.count == ports.count else { return false }
        let overlay = SingBoxConfigBuilder.ProbeOverlay(candidates: candidates, ports: ports)
        let config = SingBoxConfigBuilder.buildConfig(node, options: routeOptions, probe: overlay)
        let ok = reload(SingBoxConfigBuilder.jsonString(config))
        if ok { active = true }
        return ok
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        guard active else { return }
        active = false
        let clean = SingBoxConfigBuilder.buildConfig(node, options: routeOptions)
        _ = reload(SingBoxConfigBuilder.jsonString(clean))
    }
}
