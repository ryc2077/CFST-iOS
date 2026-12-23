import SwiftUI
import UIKit
import Combine

/// 测速主 ViewModel（iOS 16.0+ SwiftUI 界面）。
/// 真实状态、持久化与测速引擎都在 iOS 12.0+ 的 SpeedTestStore 中。
@available(iOS 16.0, *)
final class SpeedTestViewModel: ObservableObject {
    let store: SpeedTestStore

    init(store: SpeedTestStore = SpeedTestStore()) {
        self.store = store
        store.onChange = { [weak self] in
            self?.objectWillChange.send()
        }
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
        set { store.resultFilterCountryCode = newValue }
    }
    var testCount: Int {
        get { store.testCount }
        set { store.testCount = newValue }
    }
    var pingCount: Int {
        get { store.pingCount }
        set { store.pingCount = newValue }
    }
    var maxConcurrentPings: Int {
        get { store.maxConcurrentPings }
        set { store.maxConcurrentPings = newValue }
    }
    var enableDownloadTest: Bool {
        get { store.enableDownloadTest }
        set { store.enableDownloadTest = newValue }
    }
    var downloadTestCount: Int {
        get { store.downloadTestCount }
        set { store.downloadTestCount = newValue }
    }
    var downloadDuration: Int {
        get { store.downloadDuration }
        set { store.downloadDuration = newValue }
    }
    var speedLimit: Double {
        get { store.speedLimit }
        set { store.speedLimit = newValue }
    }
    var latencyLimit: Double {
        get { store.latencyLimit }
        set { store.latencyLimit = newValue }
    }
    var port: Int {
        get { store.port }
        set { store.port = newValue }
    }
    var ipMode: IPMode {
        get { store.ipMode }
        set { store.ipMode = newValue }
    }
    var useIpv6: Bool {
        get { store.useIpv6 }
        set { store.useIpv6 = newValue }
    }
    var useSpecifiedIpSegments: Bool {
        get { store.useSpecifiedIpSegments }
        set { store.useSpecifiedIpSegments = newValue }
    }
    var selectedSpecifiedIpSegments: Set<String> {
        get { store.selectedSpecifiedIpSegments }
        set { store.selectedSpecifiedIpSegments = newValue }
    }
    var sortByLatency: Bool {
        get { store.sortByLatency }
        set { store.sortByLatency = newValue }
    }
    var enableTargetProbe: Bool {
        get { store.enableTargetProbe }
        set { store.enableTargetProbe = newValue }
    }
    var targetDomain: String {
        get { store.targetDomain }
        set { store.targetDomain = newValue }
    }
    var targetWsPath: String {
        get { store.targetWsPath }
        set { store.targetWsPath = newValue }
    }
    var targetCountryCode: String {
        get { store.targetCountryCode }
        set { store.targetCountryCode = newValue }
    }

    // MARK: - 动作

    func startSpeedTest() { store.startSpeedTest() }
    func stopSpeedTest() { store.stopSpeedTest() }
    func clearResults() { store.clearResults() }
    func toggleSort() { store.toggleSort() }
    func copyIp(_ ip: String) { store.copyIp(ip) }
    func copyBestIp() { store.copyBestIp() }
    func exportCsvFile() -> URL? { store.exportCsvFile() }
    func resetDefaults() { store.resetDefaults() }
    func updateOfficialIpRanges() { store.updateOfficialIpRanges() }
    func clearHistory() { store.clearHistory() }
    func deleteHistoryBatch(_ batch: HistoryBatch) { store.deleteHistoryBatch(batch) }
    func showToast(_ message: String) { store.showToast(message) }
}
