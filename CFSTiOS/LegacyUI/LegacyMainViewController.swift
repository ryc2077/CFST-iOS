import UIKit

/// iOS 12.0–15.x 传统 UIKit 主界面（与 SwiftUI 版共用 SpeedTestStore / SpeedTestEngine）
final class LegacyMainViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let store: SpeedTestStore

    // MARK: - Views

    private let headerStack = UIStackView()
    private let statusCard = LegacyTheme.makeGlassCard(cornerRadius: 22)
    private let statusLabel = UILabel()
    private let bestIpLabel = UILabel()
    private let currentIpLabel = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let progressTextLabel = UILabel()
    private let sortControl = UISegmentedControl(items: ["速度优先", "延迟优先"])
    private let ipModeControl = UISegmentedControl(items: ["IPv4", "IPv6", "双栈"])
    private let probeLabel = UILabel()

    private let controlStack = UIStackView()
    private let startStopButton = UIButton(type: .system)
    private let countryButton = UIButton(type: .system)
    private let actionStack = UIStackView()
    private let copyBestButton = UIButton(type: .system)
    private let clearButton = UIButton(type: .system)

    private let resultHeader = UIStackView()
    private let resultsCountLabel = UILabel()
    private let exportButton = UIButton(type: .system)

    private let filterScroll = UIScrollView()
    private let filterStack = UIStackView()
    private var filterOptions: [CountryFilterOption] = []

    private let tableView = UITableView(frame: .zero, style: .plain)

    // MARK: - Init

    init(store: SpeedTestStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        store.onChange = nil
    }

    // MARK: - Lifecycle

    override func loadView() {
        view = LegacyGradientView(frame: UIScreen.main.bounds)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "CFST 测速"
        setupNavigation()
        setupHeader()
        setupTable()
        setupConstraints()

        store.onChange = { [weak self] in
            self?.refreshUI()
        }
        refreshUI()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            LegacyTheme.configureNavigationBar(nav.navigationBar)
        }
        refreshUI()
    }

    private func setupNavigation() {
        let historyItem = UIBarButtonItem(title: "历史", style: .plain, target: self, action: #selector(openHistory))
        let settingsItem = UIBarButtonItem(title: "设置", style: .plain, target: self, action: #selector(openSettings))
        navigationItem.leftBarButtonItem = historyItem
        navigationItem.rightBarButtonItem = settingsItem
        navigationItem.backBarButtonItem = UIBarButtonItem(title: "返回", style: .plain, target: nil, action: nil)
    }

    // MARK: - Header setup

    private func setupHeader() {
        headerStack.axis = .vertical
        headerStack.spacing = 10
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(headerStack)

        setupStatusCard()
        setupControlRow()
        setupModeRow()
        setupActionRow()
        setupResultHeader()
        setupFilterBar()
    }

    private func setupStatusCard() {
        statusLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        statusLabel.textColor = LegacyTheme.textPrimary
        statusLabel.numberOfLines = 1
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.setContentCompressionResistancePriority(UILayoutPriority(700), for: .horizontal)

        bestIpLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        bestIpLabel.textColor = LegacyTheme.textPrimary
        bestIpLabel.textAlignment = .left
        bestIpLabel.numberOfLines = 1
        bestIpLabel.adjustsFontSizeToFitWidth = true
        bestIpLabel.minimumScaleFactor = 0.5

        currentIpLabel.font = LegacyTheme.monoFont(11)
        currentIpLabel.textColor = LegacyTheme.textSecondary
        currentIpLabel.numberOfLines = 1
        currentIpLabel.adjustsFontSizeToFitWidth = true
        currentIpLabel.minimumScaleFactor = 0.55

        progressView.progressTintColor = LegacyTheme.accent
        progressView.trackTintColor = UIColor.white.withAlphaComponent(0.16)
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.heightAnchor.constraint(equalToConstant: 4).isActive = true

        sortControl.selectedSegmentIndex = 0
        sortControl.tintColor = LegacyTheme.accent
        sortControl.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        if #available(iOS 13.0, *) {
            sortControl.selectedSegmentTintColor = LegacyTheme.accent
        }
        sortControl.setTitleTextAttributes([NSAttributedString.Key.foregroundColor: UIColor.white], for: .normal)
        sortControl.setTitleTextAttributes([NSAttributedString.Key.foregroundColor: UIColor.white], for: .selected)
        sortControl.addTarget(self, action: #selector(sortChanged(_:)), for: .valueChanged)

        progressTextLabel.font = LegacyTheme.monoFont(11)
        progressTextLabel.textColor = LegacyTheme.textSecondary
        progressTextLabel.textAlignment = .right
        progressTextLabel.setContentHuggingPriority(.required, for: .horizontal)

        let bottomRow = UIStackView(arrangedSubviews: [sortControl, progressTextLabel])
        bottomRow.axis = .horizontal
        bottomRow.spacing = 8
        bottomRow.alignment = .center

        probeLabel.font = UIFont.systemFont(ofSize: 11, weight: .regular)
        probeLabel.textColor = LegacyTheme.accent
        probeLabel.numberOfLines = 1
        probeLabel.lineBreakMode = .byTruncatingMiddle
        probeLabel.isHidden = true

        let contentStack = UIStackView(arrangedSubviews: [statusLabel, bestIpLabel, currentIpLabel, progressView, bottomRow, probeLabel])
        contentStack.axis = .vertical
        contentStack.spacing = 8
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        statusCard.contentView.addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: statusCard.contentView.leadingAnchor, constant: 14),
            contentStack.trailingAnchor.constraint(equalTo: statusCard.contentView.trailingAnchor, constant: -14),
            contentStack.topAnchor.constraint(equalTo: statusCard.contentView.topAnchor, constant: 14),
            contentStack.bottomAnchor.constraint(equalTo: statusCard.contentView.bottomAnchor, constant: -14)
        ])

        headerStack.addArrangedSubview(statusCard)
    }

    private func setupControlRow() {
        controlStack.axis = .horizontal
        controlStack.spacing = 10
        controlStack.alignment = .fill

        startStopButton.translatesAutoresizingMaskIntoConstraints = false
        startStopButton.heightAnchor.constraint(equalToConstant: 46).isActive = true
        startStopButton.addTarget(self, action: #selector(toggleTest), for: .touchUpInside)

        countryButton.translatesAutoresizingMaskIntoConstraints = false
        countryButton.heightAnchor.constraint(equalToConstant: 46).isActive = true
        countryButton.widthAnchor.constraint(equalToConstant: 132).isActive = true
        countryButton.layer.cornerRadius = 14
        countryButton.layer.masksToBounds = true
        countryButton.backgroundColor = UIColor.white.withAlphaComponent(0.10)
        countryButton.layer.borderWidth = 1
        countryButton.layer.borderColor = UIColor.white.withAlphaComponent(0.20).cgColor
        countryButton.setTitleColor(UIColor.white, for: .normal)
        countryButton.setTitleColor(UIColor.white.withAlphaComponent(0.4), for: .disabled)
        countryButton.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        countryButton.titleLabel?.lineBreakMode = .byTruncatingTail
        countryButton.addTarget(self, action: #selector(chooseCountry), for: .touchUpInside)

        controlStack.addArrangedSubview(startStopButton)
        controlStack.addArrangedSubview(countryButton)
        headerStack.addArrangedSubview(controlStack)
    }

    private func setupModeRow() {
        ipModeControl.selectedSegmentIndex = 0
        ipModeControl.tintColor = LegacyTheme.accent
        ipModeControl.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        if #available(iOS 13.0, *) {
            ipModeControl.selectedSegmentTintColor = LegacyTheme.accent
        }
        ipModeControl.setTitleTextAttributes([NSAttributedString.Key.foregroundColor: UIColor.white], for: .normal)
        ipModeControl.setTitleTextAttributes([NSAttributedString.Key.foregroundColor: UIColor.white], for: .selected)
        ipModeControl.translatesAutoresizingMaskIntoConstraints = false
        ipModeControl.heightAnchor.constraint(equalToConstant: 34).isActive = true
        ipModeControl.addTarget(self, action: #selector(ipModeChanged(_:)), for: .valueChanged)
        headerStack.addArrangedSubview(ipModeControl)
    }

    private func setupActionRow() {
        actionStack.axis = .horizontal
        actionStack.spacing = 10
        actionStack.distribution = .fillEqually

        copyBestButton.setTitle("复制最佳", for: .normal)
        clearButton.setTitle("清空结果", for: .normal)
        LegacyTheme.styleCardButton(copyBestButton)
        LegacyTheme.styleCardButton(clearButton)
        copyBestButton.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        clearButton.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        copyBestButton.translatesAutoresizingMaskIntoConstraints = false
        clearButton.translatesAutoresizingMaskIntoConstraints = false
        copyBestButton.heightAnchor.constraint(equalToConstant: 34).isActive = true
        clearButton.heightAnchor.constraint(equalToConstant: 34).isActive = true

        copyBestButton.addTarget(self, action: #selector(copyBest), for: .touchUpInside)
        clearButton.addTarget(self, action: #selector(clearResults), for: .touchUpInside)

        actionStack.addArrangedSubview(copyBestButton)
        actionStack.addArrangedSubview(clearButton)
        headerStack.addArrangedSubview(actionStack)
    }

    private func setupResultHeader() {
        resultHeader.axis = .horizontal
        resultHeader.spacing = 8
        resultHeader.alignment = .center

        resultsCountLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        resultsCountLabel.textColor = LegacyTheme.textSecondary

        exportButton.setTitle("导出 CSV", for: .normal)
        LegacyTheme.stylePillButton(exportButton)
        exportButton.translatesAutoresizingMaskIntoConstraints = false
        exportButton.heightAnchor.constraint(equalToConstant: 30).isActive = true
        exportButton.addTarget(self, action: #selector(exportCsv(_:)), for: .touchUpInside)

        let spacer = UIView()
        spacer.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)

        resultHeader.addArrangedSubview(resultsCountLabel)
        resultHeader.addArrangedSubview(spacer)
        resultHeader.addArrangedSubview(exportButton)
        headerStack.addArrangedSubview(resultHeader)
    }

    private func setupFilterBar() {
        filterScroll.showsHorizontalScrollIndicator = false
        filterScroll.translatesAutoresizingMaskIntoConstraints = false
        filterScroll.heightAnchor.constraint(equalToConstant: 36).isActive = true

        filterStack.axis = .horizontal
        filterStack.spacing = 8
        filterStack.alignment = .center
        filterStack.translatesAutoresizingMaskIntoConstraints = false

        filterScroll.addSubview(filterStack)
        NSLayoutConstraint.activate([
            filterStack.leadingAnchor.constraint(equalTo: filterScroll.contentLayoutGuide.leadingAnchor),
            filterStack.trailingAnchor.constraint(equalTo: filterScroll.contentLayoutGuide.trailingAnchor),
            filterStack.topAnchor.constraint(equalTo: filterScroll.contentLayoutGuide.topAnchor),
            filterStack.bottomAnchor.constraint(equalTo: filterScroll.contentLayoutGuide.bottomAnchor),
            filterStack.heightAnchor.constraint(equalTo: filterScroll.frameLayoutGuide.heightAnchor)
        ])
        filterScroll.isHidden = true
        headerStack.addArrangedSubview(filterScroll)
    }

    // MARK: - Table

    private func setupTable() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.backgroundColor = UIColor.clear
        tableView.separatorStyle = .none
        tableView.allowsSelection = true
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 96
        tableView.contentInset = UIEdgeInsets(top: 4, left: 0, bottom: 16, right: 0)
        tableView.register(LegacyResultCell.self, forCellReuseIdentifier: LegacyResultCell.reuseIdentifier)
        view.addSubview(tableView)
    }

    private func setupConstraints() {
        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            headerStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            headerStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),

            tableView.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 6),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])
    }

    // MARK: - Refresh UI

    private func refreshUI() {
        statusLabel.text = store.statusMessage
        currentIpLabel.text = store.currentIp.isEmpty ? "目标节点：—" : "当前：\(store.currentIp)"

        if let best = store.filteredResults.first {
            bestIpLabel.text = "🏆 \(best.countryFlag) \(best.ipAddress)"
        } else {
            bestIpLabel.text = "🏆 最佳 IP —"
        }

        progressView.progress = Float(store.progressFraction)
        progressView.progressTintColor = store.isTesting ? LegacyTheme.accent : LegacyTheme.green
        progressTextLabel.text = "\(store.progressCurrent)/\(store.progressTotal)"

        ipModeControl.selectedSegmentIndex = store.ipMode.rawValue
        ipModeControl.isEnabled = !store.isTesting

        sortControl.selectedSegmentIndex = store.sortByLatency ? 1 : 0
        sortControl.isEnabled = !store.isTesting

        if store.isTesting {
            startStopButton.setTitle("停止测速", for: .normal)
            LegacyTheme.stylePrimaryButton(startStopButton, color: LegacyTheme.red)
        } else {
            startStopButton.setTitle("开始测速", for: .normal)
            LegacyTheme.stylePrimaryButton(startStopButton, color: LegacyTheme.accent)
        }

        let option = store.targetCountryOption
        let countryTitle = store.targetCountryCode.isEmpty ? "🌐 不限国家 ▾" : "\(option.flag) \(option.name) ▾"
        countryButton.setTitle(countryTitle, for: .normal)
        countryButton.isEnabled = !store.isTesting

        copyBestButton.isEnabled = !store.filteredResults.isEmpty
        clearButton.isEnabled = !store.results.isEmpty && !store.isTesting
        exportButton.isEnabled = !store.filteredResults.isEmpty

        resultsCountLabel.text = "结果 \(store.filteredResults.count)/\(store.results.count)"

        if store.isDomainProbeActive {
            let domain = DomainProber.cleanDomain(store.targetDomain)
            probeLabel.text = store.isWsProbeActive
                ? "⚡ 专属通道穿透校验已开启（\(domain)）"
                : "🛡 自定义域名连通性校验已开启（\(domain)）"
            probeLabel.textColor = store.isWsProbeActive ? LegacyTheme.purple : LegacyTheme.accent
            probeLabel.isHidden = false
        } else {
            probeLabel.isHidden = true
        }

        rebuildFilterChips()
        tableView.reloadData()
    }

    private func rebuildFilterChips() {
        for subview in filterStack.arrangedSubviews {
            filterStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        guard !store.results.isEmpty else {
            filterOptions = []
            filterScroll.isHidden = true
            return
        }

        filterScroll.isHidden = false
        filterOptions = []

        filterOptions.append(CountryFilterOption.any)
        let anyButton = makeChipButton(
            title: "🌐 不限国家 (\(store.results.count))",
            selected: store.resultFilterCountryCode.isEmpty,
            tag: 0
        )
        filterStack.addArrangedSubview(anyButton)

        let entries = store.availableResultCountries
        filterOptions.append(contentsOf: entries.map { $0.option })

        for (index, entry) in entries.enumerated() {
            let btn = makeChipButton(
                title: "\(entry.option.flag) \(entry.option.name) (\(entry.count))",
                selected: store.resultFilterCountryCode == entry.option.code,
                tag: index + 1
            )
            filterStack.addArrangedSubview(btn)
        }
    }

    private func makeChipButton(title: String, selected: Bool, tag: Int) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.tag = tag
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: 32).isActive = true
        LegacyTheme.stylePillButton(button, selected: selected)
        button.addTarget(self, action: #selector(filterChipTapped(_:)), for: .touchUpInside)
        return button
    }

    // MARK: - Actions

    @objc private func toggleTest() {
        if store.isTesting {
            store.stopSpeedTest()
        } else {
            store.startSpeedTest()
        }
    }

    @objc private func sortChanged(_ sender: UISegmentedControl) {
        store.sortByLatency = (sender.selectedSegmentIndex == 1)
    }

    @objc private func ipModeChanged(_ sender: UISegmentedControl) {
        store.ipMode = IPMode(rawValue: sender.selectedSegmentIndex) ?? .ipv4
    }

    @objc private func chooseCountry() {
        let alert = UIAlertController(title: "测速目标国家", message: nil, preferredStyle: .actionSheet)

        for option in ColoCountryMapper.selectableCountries {
            let action = UIAlertAction(title: option.displayLabel, style: .default) { [weak self] _ in
                self?.store.targetCountryCode = option.code
            }
            alert.addAction(action)
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))

        if let popover = alert.popoverPresentationController {
            popover.sourceView = countryButton
            popover.sourceRect = countryButton.bounds
        }
        present(alert, animated: true, completion: nil)
    }

    @objc private func copyBest() {
        store.copyBestIp()
    }

    @objc private func clearResults() {
        store.clearResults()
    }

    @objc private func filterChipTapped(_ sender: UIButton) {
        guard sender.tag >= 0 && sender.tag < filterOptions.count else { return }
        store.resultFilterCountryCode = filterOptions[sender.tag].code
    }

    @objc private func exportCsv(_ sender: UIButton) {
        guard let url = store.exportCsvFile() else { return }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = sender
            popover.sourceRect = sender.bounds
        }
        present(activity, animated: true, completion: nil)
    }

    @objc private func openSettings() {
        let vc = LegacySettingsViewController(store: store)
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func openHistory() {
        let vc = LegacyHistoryViewController(store: store)
        navigationController?.pushViewController(vc, animated: true)
    }

    // MARK: - UITableViewDataSource

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return store.filteredResults.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: LegacyResultCell.reuseIdentifier, for: indexPath)
        if let resultCell = cell as? LegacyResultCell, indexPath.row < store.filteredResults.count {
            let item = store.filteredResults[indexPath.row]
            resultCell.configure(rank: indexPath.row + 1, result: item)
        }
        return cell
    }

    // MARK: - UITableViewDelegate

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < store.filteredResults.count else { return }
        store.copyIp(store.filteredResults[indexPath.row].ipAddress)
    }
}

// MARK: - 结果卡片 Cell

final class LegacyResultCell: UITableViewCell {
    static let reuseIdentifier = "LegacyResultCell"

    private let cardView = UIView()
    private let rankLabel = UILabel()
    private let ipLabel = UILabel()
    private let regionLabel = UILabel()
    private let metricsStack = UIStackView()

    private let latencyValueLabel = UILabel()
    private let speedValueLabel = UILabel()
    private let lossValueLabel = UILabel()
    private let countryValueLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = UIColor.clear
        contentView.backgroundColor = UIColor.clear
        selectionStyle = .none
        setupViews()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        cardView.translatesAutoresizingMaskIntoConstraints = false
        cardView.backgroundColor = LegacyTheme.card
        cardView.layer.cornerRadius = 16
        cardView.layer.masksToBounds = true
        cardView.layer.borderWidth = 1
        cardView.layer.borderColor = LegacyTheme.border.cgColor
        contentView.addSubview(cardView)

        NSLayoutConstraint.activate([
            cardView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            cardView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            cardView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 5),
            cardView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -5)
        ])

        rankLabel.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        rankLabel.textColor = LegacyTheme.textPrimary
        rankLabel.textAlignment = .center
        rankLabel.layer.cornerRadius = 9
        rankLabel.layer.masksToBounds = true
        rankLabel.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        rankLabel.translatesAutoresizingMaskIntoConstraints = false
        rankLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        rankLabel.heightAnchor.constraint(equalToConstant: 20).isActive = true

        ipLabel.font = LegacyTheme.monoFont(13, weight: .semibold)
        ipLabel.textColor = LegacyTheme.textPrimary
        ipLabel.numberOfLines = 1
        ipLabel.adjustsFontSizeToFitWidth = true
        ipLabel.minimumScaleFactor = 0.5

        regionLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        regionLabel.textColor = LegacyTheme.textPrimary
        regionLabel.textAlignment = .center
        regionLabel.numberOfLines = 1
        regionLabel.layer.cornerRadius = 9
        regionLabel.layer.masksToBounds = true
        regionLabel.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        regionLabel.translatesAutoresizingMaskIntoConstraints = false
        regionLabel.heightAnchor.constraint(equalToConstant: 20).isActive = true
        regionLabel.setContentCompressionResistancePriority(UILayoutPriority(760), for: .horizontal)

        let topSpacer = UIView()
        topSpacer.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
        let topRow = UIStackView(arrangedSubviews: [rankLabel, topSpacer, regionLabel])
        topRow.axis = .horizontal
        topRow.spacing = 8
        topRow.alignment = .center

        let latencyItem = makeMetricItem(title: "延迟", valueLabel: latencyValueLabel)
        let speedItem = makeMetricItem(title: "下载速度", valueLabel: speedValueLabel)
        let lossItem = makeMetricItem(title: "丢包率", valueLabel: lossValueLabel)
        let countryItem = makeMetricItem(title: "国家/地区", valueLabel: countryValueLabel)

        metricsStack.axis = .horizontal
        metricsStack.spacing = 6
        metricsStack.alignment = .top
        metricsStack.distribution = .fillEqually
        metricsStack.addArrangedSubview(latencyItem)
        metricsStack.addArrangedSubview(speedItem)
        metricsStack.addArrangedSubview(lossItem)
        metricsStack.addArrangedSubview(countryItem)

        let vStack = UIStackView(arrangedSubviews: [topRow, ipLabel, metricsStack])
        vStack.axis = .vertical
        vStack.spacing = 8
        vStack.translatesAutoresizingMaskIntoConstraints = false

        cardView.addSubview(vStack)
        NSLayoutConstraint.activate([
            vStack.leadingAnchor.constraint(equalTo: cardView.leadingAnchor, constant: 12),
            vStack.trailingAnchor.constraint(equalTo: cardView.trailingAnchor, constant: -12),
            vStack.topAnchor.constraint(equalTo: cardView.topAnchor, constant: 11),
            vStack.bottomAnchor.constraint(equalTo: cardView.bottomAnchor, constant: -11)
        ])
    }

    private func makeMetricItem(title: String, valueLabel: UILabel) -> UIView {
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = UIFont.systemFont(ofSize: 10)
        titleLabel.textColor = LegacyTheme.textSecondary

        valueLabel.font = LegacyTheme.monoFont(11, weight: .semibold)
        valueLabel.textColor = LegacyTheme.textPrimary
        valueLabel.numberOfLines = 1
        valueLabel.adjustsFontSizeToFitWidth = true
        valueLabel.minimumScaleFactor = 0.75

        let stack = UIStackView(arrangedSubviews: [titleLabel, valueLabel])
        stack.axis = .vertical
        stack.spacing = 2
        stack.alignment = .leading
        return stack
    }

    func configure(rank: Int, result: SpeedTestResult) {
        rankLabel.text = " #\(rank) "
        rankLabel.backgroundColor = rank <= 3
            ? LegacyTheme.accent.withAlphaComponent(0.55)
            : UIColor.white.withAlphaComponent(0.12)

        ipLabel.text = result.ipAddress

        let colo = result.regionCode.isEmpty ? "N/A" : result.regionCode
        regionLabel.text = " \(result.countryFlag) \(colo) "

        latencyValueLabel.text = String(format: "%.1f ms", result.avgLatency)
        latencyValueLabel.textColor = latencyColor(result.avgLatency)

        speedValueLabel.text = String(format: "%.2f MB/s", result.downloadSpeed)
        speedValueLabel.textColor = speedColor(result.downloadSpeed)

        lossValueLabel.text = String(format: "%.0f%%", result.packetLoss)
        lossValueLabel.textColor = result.packetLoss == 0 ? LegacyTheme.green : LegacyTheme.orange

        countryValueLabel.text = "\(result.countryFlag) \(result.countryName)"
        countryValueLabel.textColor = LegacyTheme.textSecondary
    }

    private func latencyColor(_ ms: Double) -> UIColor {
        if ms < 120 { return LegacyTheme.green }
        if ms < 220 { return LegacyTheme.orange }
        return LegacyTheme.red
    }

    private func speedColor(_ speed: Double) -> UIColor {
        if speed >= 10 { return LegacyTheme.green }
        if speed >= 3 { return LegacyTheme.accent }
        return LegacyTheme.textPrimary
    }
}
