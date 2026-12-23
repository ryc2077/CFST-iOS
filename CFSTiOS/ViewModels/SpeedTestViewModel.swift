import SwiftUI
import UIKit
import Combine

/// 测速主 ViewModel（iOS 16.0+ SwiftUI 界面）。
/// 真实状态、持久化与测速引擎都在 iOS 12.0+ 的 SpeedTestStore 中。
///
/// ObservableObject 约定：`objectWillChange.send()` 必须在值变更**之前**发出，
/// 否则 SwiftUI 可能拿到已经变更后的值（或根本收不到通知），导致
/// IPv4 / IPv6 / 双栈、国家筛选、排序、设置项等界面看起来“点了没反应”。
@available(iOS 16.0, *)
final class SpeedTestViewModel: ObservableObject {
    let store: SpeedTestStore

    /// 正在把 ViewModel 的写入同步进 store。store 同步回调 onChange 时跳过重复通知，
    /// 因为外层已经按约定在写入前发送过 objectWillChange。
    private var isApplyingStoreMutation = false

    init(store: SpeedTestStore = SpeedTestStore()) {
        self.store = store
        store.onChange = { [weak self] in
            guard let self = self else { return }
            // 由 mutateStore 同步触发的回调：already notified before mutation.
            if self.isApplyingStoreMutation { return }
            // 引擎/网络等后台更新：统一回到主线程再通知 SwiftUI。
            if Thread.isMainThread {
                self.objectWillChange.send()
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.objectWillChange.send()
                }
            }
        }
    }

    /// 按 SwiftUI ObservableObject 约定：先发送 objectWillChange，再修改 store。
    private func mutateStore(_ mutation: () -> Void) {
        objectWillChange.send()
        isApplyingStoreMutation = true
        defer { isApplyingStoreMutation = false }
        mutation()
    }

    // MARK: - UI 状态（只读镜像）

    var isTesting: Bool { store.isTesting }
    var progressCurrent: Int { store.progressCurrent }
    var progressTotal: Int { store.progressTotal }
    var currentIp: String { store.currentIp }
    var statusMessage: String { store.statusMessage }
    var toastMessage: String? { store.toastMessage }
    var results: [SpeedTestResult] { store.results }
    var historyBatches: [HistoryBatch] { store.historyBatches }
    var isUpdatingIpList: Bool { store.isUpdatingIpList }
    var lastIpUpdateText: String { store.lastIpUpdateText }
    var availableIpSegments: [String] { store.availableIpSegments }

    var availableResultCountries: [(option: CountryFilterOption, count: Int)] {
        store.availableResultCountries
    }
    var filteredResults: [SpeedTestResult] { store.filteredResults }
    var targetCountryOption: CountryFilterOption { store.targetCountryOption }
    var isWsProbeActive: Bool { store.isWsProbeActive }
    var isDomainProbeActive: Bool { store.isDomainProbeActive }
    var progressFraction: Double { store.progressFraction }

    // MARK: - 持久化配置（双向）

    var resultFilterCountryCode: String {
        get { store.resultFilterCountryCode }
        set {
            guard store.resultFilterCountryCode != newValue else { return }
            mutateStore { store.resultFilterCountryCode = newValue }
        }
    }
    var testCount: Int {
        get { store.testCount }
        set {
            guard store.testCount != newValue else { return }
            mutateStore { store.testCount = newValue }
        }
    }
    var pingCount: Int {
        get { store.pingCount }
        set {
            guard store.pingCount != newValue else { return }
            mutateStore { store.pingCount = newValue }
        }
    }
    var maxConcurrentPings: Int {
        get { store.maxConcurrentPings }
        set {
            guard store.maxConcurrentPings != newValue else { return }
            mutateStore { store.maxConcurrentPings = newValue }
        }
    }
    var enableDownloadTest: Bool {
        get { store.enableDownloadTest }
        set {
            guard store.enableDownloadTest != newValue else { return }
            mutateStore { store.enableDownloadTest = newValue }
        }
    }
    var downloadTestCount: Int {
        get { store.downloadTestCount }
        set {
            guard store.downloadTestCount != newValue else { return }
            mutateStore { store.downloadTestCount = newValue }
        }
    }
    var downloadDuration: Int {
        get { store.downloadDuration }
        set {
            guard store.downloadDuration != newValue else { return }
            mutateStore { store.downloadDuration = newValue }
        }
    }
    var speedLimit: Double {
        get { store.speedLimit }
        set {
            guard store.speedLimit != newValue else { return }
            mutateStore { store.speedLimit = newValue }
        }
    }
    var latencyLimit: Double {
        get { store.latencyLimit }
        set {
            guard store.latencyLimit != newValue else { return }
            mutateStore { store.latencyLimit = newValue }
        }
    }
    var port: Int {
        get { store.port }
        set {
            guard store.port != newValue else { return }
            mutateStore { store.port = newValue }
        }
    }
    var ipMode: IPMode {
        get { store.ipMode }
        set {
            // 值相等时直接返回：避免与 store.onChange 互相触发。
            guard store.ipMode != newValue else { return }
            mutateStore { store.ipMode = newValue }
        }
    }
    var useIpv6: Bool {
        get { store.useIpv6 }
        set {
            guard store.useIpv6 != newValue else { return }
            mutateStore { store.useIpv6 = newValue }
        }
    }
    var useSpecifiedIpSegments: Bool {
        get { store.useSpecifiedIpSegments }
        set {
            guard store.useSpecifiedIpSegments != newValue else { return }
            mutateStore { store.useSpecifiedIpSegments = newValue }
        }
    }
    var selectedSpecifiedIpSegments: Set<String> {
        get { store.selectedSpecifiedIpSegments }
        set {
            guard store.selectedSpecifiedIpSegments != newValue else { return }
            mutateStore { store.selectedSpecifiedIpSegments = newValue }
        }
    }
    var sortByLatency: Bool {
        get { store.sortByLatency }
        set {
            guard store.sortByLatency != newValue else { return }
            mutateStore { store.sortByLatency = newValue }
        }
    }
    var enableTargetProbe: Bool {
        get { store.enableTargetProbe }
        set {
            guard store.enableTargetProbe != newValue else { return }
            mutateStore { store.enableTargetProbe = newValue }
        }
    }
    var targetDomain: String {
        get { store.targetDomain }
        set {
            guard store.targetDomain != newValue else { return }
            mutateStore { store.targetDomain = newValue }
        }
    }
    var targetWsPath: String {
        get { store.targetWsPath }
        set {
            guard store.targetWsPath != newValue else { return }
            mutateStore { store.targetWsPath = newValue }
        }
    }
    var targetCountryCode: String {
        get { store.targetCountryCode }
        set {
            guard store.targetCountryCode != newValue else { return }
            mutateStore { store.targetCountryCode = newValue }
        }
    }

    // MARK: - 动作

    func startSpeedTest() { mutateStore { store.startSpeedTest() } }
    func stopSpeedTest() { mutateStore { store.stopSpeedTest() } }
    func clearResults() { mutateStore { store.clearResults() } }
    func toggleSort() { mutateStore { store.toggleSort() } }
    func copyIp(_ ip: String) { mutateStore { store.copyIp(ip) } }
    func copyBestIp() { mutateStore { store.copyBestIp() } }
    func exportCsvFile() -> URL? {
        var url: URL?
        mutateStore { url = store.exportCsvFile() }
        return url
    }
    func resetDefaults() { mutateStore { store.resetDefaults() } }
    func updateOfficialIpRanges() { mutateStore { store.updateOfficialIpRanges() } }
    func clearHistory() { mutateStore { store.clearHistory() } }
    func deleteHistoryBatch(_ batch: HistoryBatch) { mutateStore { store.deleteHistoryBatch(batch) } }
    func showToast(_ message: String) { mutateStore { store.showToast(message) } }
}
