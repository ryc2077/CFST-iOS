import Foundation
import Libbox
#if canImport(NetworkExtension)
import NetworkExtension
#endif

/// App 进程内「临时探测服务」用的 Libbox 平台接口：不提供 TUN、不提供系统代理、不提供 shell。
/// 仅用于 Stage-2 真·实测（mixed inbound 无 TUN sing-box 实例）。
final class ProbePlatformInterface: NSObject, LibboxPlatformInterfaceProtocol, LibboxCommandServerHandlerProtocol {

    private func unsupported(_ what: String) -> NSError {
        NSError(domain: "CFNewProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(what) not supported in probe service"])
    }

    // MARK: - LibboxPlatformInterfaceProtocol

    func autoDetectInterfaceControl(_ fd: Int32) throws {}

    func cancelNotification(_ identifier: String?, typeID: Int32) throws {}

    func checkPlatformShell() throws {}

    func clearDNSCache() {}

    func closeDefaultInterfaceMonitor(_ listener: LibboxInterfaceUpdateListenerProtocol?) throws {}

    func closeNeighborMonitor(_ listener: LibboxNeighborUpdateListenerProtocol?) throws {}

    func createBridge(_ options: LibboxBridgeOptions?) throws -> LibboxBridgeSessionProtocol {
        throw unsupported("createBridge")
    }

    func findConnectionOwner(
        _ ipProtocol: Int32,
        sourceAddress: String?,
        sourcePort: Int32,
        destinationAddress: String?,
        destinationPort: Int32
    ) throws -> LibboxConnectionOwner {
        throw unsupported("findConnectionOwner")
    }

    func getInterfaces() throws -> LibboxNetworkInterfaceIteratorProtocol {
        throw unsupported("getInterfaces")
    }

    func includeAllNetworks() -> Bool { false }

    func localDNSTransport() -> LibboxLocalDNSTransportProtocol? { nil }

    func lookupSFTPServer(_ error: NSErrorPointer) -> String { "" }

    func lookupUser(_ username: String?) throws -> LibboxPlatformUser {
        throw unsupported("lookupUser")
    }

    func openShellSession(
        _ user: LibboxPlatformUser?,
        command: String?,
        environ: LibboxStringIteratorProtocol?,
        term: String?,
        rows: Int32,
        cols: Int32
    ) throws -> LibboxShellSessionProtocol {
        throw unsupported("openShellSession")
    }

    func openTun(_ options: LibboxTunOptionsProtocol?, ret0_: UnsafeMutablePointer<Int32>?) throws {
        throw unsupported("openTun")
    }

    func readSystemSSHHostKey(_ error: NSErrorPointer) -> String { "" }

    func readWIFIState() -> LibboxWIFIState? { nil }

    func registerMyInterface(_ name: String?) {}

    func sendNotification(_ notification: LibboxNotification?) throws {}

    func startDefaultInterfaceMonitor(_ listener: LibboxInterfaceUpdateListenerProtocol?) throws {}

    func startNeighborMonitor(_ listener: LibboxNeighborUpdateListenerProtocol?) throws {}

    func tailscaleHostname() -> String { "" }

    func underAppStore() -> Bool { false }

    func underNetworkExtension() -> Bool { false }

    func usePlatformAutoDetectInterfaceControl() -> Bool { false }

    func usePlatformBridge() -> Bool { false }

    func usePlatformShell() -> Bool { false }

    // MARK: - LibboxCommandServerHandlerProtocol

    func connectSSHAgent(_ ret0_: UnsafeMutablePointer<Int32>?) throws {
        throw unsupported("connectSSHAgent")
    }

    func getSystemProxyStatus() throws -> LibboxSystemProxyStatus {
        throw unsupported("getSystemProxyStatus")
    }

    func serviceReload() throws {
        throw unsupported("serviceReload")
    }

    func serviceStop() throws {}

    func setSystemProxyEnabled(_ enabled: Bool) throws {
        throw unsupported("setSystemProxyEnabled")
    }

    func triggerNativeCrash() throws {}

    func writeDebugMessage(_ message: String?) {}
}
