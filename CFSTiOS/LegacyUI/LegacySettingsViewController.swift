import UIKit

/// iOS 12.0–15.x 传统 UIKit 设置页
final class LegacySettingsViewController: UITableViewController {

    private let store: SpeedTestStore

    private enum Row {
        case testCount
        case pingCount
        case maxConcurrent
        case latencyLimit
        case enableDownload
        case downloadCount
        case downloadDuration
        case speedLimit
        case targetCountry
        case ipMode
        case port
        case useSpecified
        case selectSegments
        case updateOfficial
        case lastUpdate
        case enableTargetProbe
        case targetDomain
        case targetWsPath
        case probeMode
        case resetDefaults
    }

    private let switchCellID = "LegacySwitchCell"
    private let stepperCellID = "LegacyStepperCell"
    private let textFieldCellID = "LegacyTextFieldCell"
    private let valueCellID = "LegacyValueCell"
    private let segmentedCellID = "LegacySegmentedCell"

    init(store: SpeedTestStore) {
        self.store = store
        super.init(style: .grouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        store.onIpListUpdate = nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "设置"
        tableView.backgroundColor = LegacyTheme.background
        tableView.separatorColor = UIColor.white.withAlphaComponent(0.12)
        tableView.keyboardDismissMode = .onDrag
        tableView.cellLayoutMarginsFollowReadableWidth = true
        tableView.register(LegacySwitchCell.self, forCellReuseIdentifier: switchCellID)
        tableView.register(LegacyStepperCell.self, forCellReuseIdentifier: stepperCellID)
        tableView.register(LegacyTextFieldCell.self, forCellReuseIdentifier: textFieldCellID)
        tableView.register(LegacyValueCell.self, forCellReuseIdentifier: valueCellID)
        tableView.register(LegacySegmentedCell.self, forCellReuseIdentifier: segmentedCellID)

        store.onIpListUpdate = { [weak self] in
            self?.tableView.reloadData()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            LegacyTheme.configureNavigationBar(nav.navigationBar)
        }
        tableView.reloadData()
    }

    // MARK: - Sections

    private func sections() -> [[Row]] {
        var sections: [[Row]] = []

        sections.append([.testCount, .pingCount, .maxConcurrent, .latencyLimit])

        var downloadRows: [Row] = [.enableDownload]
        if store.enableDownloadTest {
            downloadRows.append(contentsOf: [.downloadCount, .downloadDuration, .speedLimit])
        }
        sections.append(downloadRows)

        var ipRows: [Row] = [.targetCountry, .ipMode, .port, .useSpecified]
        if store.useSpecifiedIpSegments {
            ipRows.append(.selectSegments)
        }
        ipRows.append(contentsOf: [.updateOfficial, .lastUpdate, .enableTargetProbe])
        if store.enableTargetProbe {
            ipRows.append(contentsOf: [.targetDomain, .targetWsPath, .probeMode])
        }
        sections.append(ipRows)

        sections.append([.resetDefaults])
        return sections
    }

    private func row(at indexPath: IndexPath) -> Row {
        let all = sections()
        return all[indexPath.section][indexPath.row]
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return sections().count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections()[section].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "Ping 探测参数"
        case 1: return "下载策略与阈值"
        case 2: return "IP 地址池与网络管理"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 1:
            return "提示：使用移动数据网络执行下载测速可能消耗数百 MB 流量。"
        case 2:
            return "选择特定国家后，测速会在 Ping 后自动识别机房代码并仅保留对应国家节点；默认选择「🌐 不限国家」。"
        default:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.textColor = LegacyTheme.textSecondary
            header.contentView.backgroundColor = UIColor.clear
        }
    }

    override func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        if let footer = view as? UITableViewHeaderFooterView {
            footer.textLabel?.textColor = LegacyTheme.textSecondary
            footer.contentView.backgroundColor = UIColor.clear
        }
    }

    // MARK: - Cells

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = row(at: indexPath)

        switch item {
        case .testCount:
            let cell = tableView.dequeueReusableCell(withIdentifier: stepperCellID, for: indexPath) as! LegacyStepperCell
            cell.configure(title: "测速 IP 数量", value: store.testCount, min: 10, max: 500, step: 10) { [weak self] newValue in
                self?.store.testCount = newValue
            }
            return cell

        case .pingCount:
            let cell = tableView.dequeueReusableCell(withIdentifier: stepperCellID, for: indexPath) as! LegacyStepperCell
            cell.configure(title: "单 IP Ping 次数", value: store.pingCount, min: 1, max: 10, step: 1) { [weak self] newValue in
                self?.store.pingCount = newValue
            }
            return cell

        case .maxConcurrent:
            let cell = tableView.dequeueReusableCell(withIdentifier: stepperCellID, for: indexPath) as! LegacyStepperCell
            cell.configure(title: "Ping 并发数", value: store.maxConcurrentPings, min: 1, max: 100, step: 1) { [weak self] newValue in
                self?.store.maxConcurrentPings = newValue
            }
            return cell

        case .latencyLimit:
            let cell = tableView.dequeueReusableCell(withIdentifier: textFieldCellID, for: indexPath) as! LegacyTextFieldCell
            cell.configure(
                title: "延迟上限 (ms，0 为不限)",
                text: store.latencyLimit == 0 ? "0" : String(format: "%g", store.latencyLimit),
                placeholder: "0",
                keyboard: .decimalPad
            ) { [weak self] text in
                self?.store.latencyLimit = Double(text) ?? 0
            }
            return cell

        case .enableDownload:
            let cell = tableView.dequeueReusableCell(withIdentifier: switchCellID, for: indexPath) as! LegacySwitchCell
            cell.configure(title: "启用下载测速", isOn: store.enableDownloadTest) { [weak self] isOn in
                self?.store.enableDownloadTest = isOn
                self?.tableView.reloadData()
            }
            return cell

        case .downloadCount:
            let cell = tableView.dequeueReusableCell(withIdentifier: stepperCellID, for: indexPath) as! LegacyStepperCell
            cell.configure(title: "下载测速 IP 数", value: store.downloadTestCount, min: 1, max: 50, step: 1) { [weak self] newValue in
                self?.store.downloadTestCount = newValue
            }
            return cell

        case .downloadDuration:
            let cell = tableView.dequeueReusableCell(withIdentifier: stepperCellID, for: indexPath) as! LegacyStepperCell
            cell.configure(title: "单 IP 测速时长 (秒)", value: store.downloadDuration, min: 3, max: 30, step: 1) { [weak self] newValue in
                self?.store.downloadDuration = newValue
            }
            return cell

        case .speedLimit:
            let cell = tableView.dequeueReusableCell(withIdentifier: textFieldCellID, for: indexPath) as! LegacyTextFieldCell
            cell.configure(
                title: "最低速度阈值 (MB/s)",
                text: store.speedLimit == 0 ? "0" : String(format: "%g", store.speedLimit),
                placeholder: "0",
                keyboard: .decimalPad
            ) { [weak self] text in
                self?.store.speedLimit = Double(text) ?? 0
            }
            return cell

        case .targetCountry:
            let cell = tableView.dequeueReusableCell(withIdentifier: valueCellID, for: indexPath) as! LegacyValueCell
            cell.configure(title: "测速国家筛选", detail: store.targetCountryOption.displayLabel, showsDisclosure: true)
            return cell

        case .ipMode:
            let cell = tableView.dequeueReusableCell(withIdentifier: segmentedCellID, for: indexPath) as! LegacySegmentedCell
            cell.configure(
                title: "网络协议模式",
                segments: IPMode.allCases.map { $0.title },
                selectedIndex: store.ipMode.rawValue
            ) { [weak self] index in
                self?.store.ipMode = IPMode(rawValue: index) ?? .ipv4
                self?.tableView.reloadData()
            }
            return cell

        case .port:
            let cell = tableView.dequeueReusableCell(withIdentifier: textFieldCellID, for: indexPath) as! LegacyTextFieldCell
            cell.configure(
                title: "测速端口（默认 443）",
                text: "\(store.port)",
                placeholder: "443",
                keyboard: .numberPad
            ) { [weak self] text in
                if let value = Int(text), (1...65535).contains(value) {
                    self?.store.port = value
                }
            }
            return cell

        case .useSpecified:
            let cell = tableView.dequeueReusableCell(withIdentifier: switchCellID, for: indexPath) as! LegacySwitchCell
            cell.configure(title: "启用定向网段测速", isOn: store.useSpecifiedIpSegments) { [weak self] isOn in
                self?.store.useSpecifiedIpSegments = isOn
                self?.tableView.reloadData()
            }
            return cell

        case .selectSegments:
            let cell = tableView.dequeueReusableCell(withIdentifier: valueCellID, for: indexPath) as! LegacyValueCell
            cell.configure(
                title: "选择指定网段",
                detail: "已选 \(store.selectedSpecifiedIpSegments.count) / \(store.availableIpSegments.count)",
                showsDisclosure: true
            )
            return cell

        case .updateOfficial:
            let cell = tableView.dequeueReusableCell(withIdentifier: valueCellID, for: indexPath) as! LegacyValueCell
            cell.configure(
                title: store.isUpdatingIpList ? "正在更新官方 IP 段..." : "从 Cloudflare 官方更新 IP 段",
                detail: "",
                showsDisclosure: false
            )
            cell.titleLabel.textColor = LegacyTheme.accent
            cell.selectionStyle = store.isUpdatingIpList ? .none : .default
            return cell

        case .lastUpdate:
            let cell = tableView.dequeueReusableCell(withIdentifier: valueCellID, for: indexPath) as! LegacyValueCell
            cell.configure(title: "当前列表", detail: store.lastIpUpdateText, showsDisclosure: false)
            cell.selectionStyle = .none
            return cell

        case .enableTargetProbe:
            let cell = tableView.dequeueReusableCell(withIdentifier: switchCellID, for: indexPath) as! LegacySwitchCell
            cell.configure(title: "目标域名 / 专属通道穿透校验", isOn: store.enableTargetProbe) { [weak self] isOn in
                self?.store.enableTargetProbe = isOn
                self?.tableView.reloadData()
            }
            return cell

        case .targetDomain:
            let cell = tableView.dequeueReusableCell(withIdentifier: textFieldCellID, for: indexPath) as! LegacyTextFieldCell
            cell.configure(
                title: "目标域名 / SNI",
                text: store.targetDomain,
                placeholder: "example.com",
                keyboard: .URL
            ) { [weak self] text in
                self?.store.targetDomain = text
            }
            return cell

        case .targetWsPath:
            let cell = tableView.dequeueReusableCell(withIdentifier: textFieldCellID, for: indexPath) as! LegacyTextFieldCell
            cell.configure(
                title: "专属通道路径（可选）",
                text: store.targetWsPath,
                placeholder: "/ws",
                keyboard: .default
            ) { [weak self] text in
                self?.store.targetWsPath = text
                self?.tableView.reloadData()
            }
            return cell

        case .probeMode:
            let cell = tableView.dequeueReusableCell(withIdentifier: valueCellID, for: indexPath) as! LegacyValueCell
            let isWs = store.isWsProbeActive
            cell.configure(
                title: "当前模式",
                detail: isWs ? "⚡ WebSocket 专属通道穿透校验" : "HTTPS + SNI 网页连通性校验",
                showsDisclosure: false
            )
            cell.detailLabel.textColor = isWs ? LegacyTheme.purple : LegacyTheme.accent
            cell.selectionStyle = .none
            return cell

        case .resetDefaults:
            let cell = tableView.dequeueReusableCell(withIdentifier: valueCellID, for: indexPath) as! LegacyValueCell
            cell.configure(title: "恢复默认推荐设置", detail: "", showsDisclosure: false)
            cell.titleLabel.textColor = LegacyTheme.orange
            return cell
        }
    }

    // MARK: - Selection

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        view.endEditing(true)

        switch row(at: indexPath) {
        case .targetCountry:
            presentCountryPicker(anchorIndexPath: indexPath)

        case .selectSegments:
            let vc = LegacySegmentPickerViewController(store: store)
            navigationController?.pushViewController(vc, animated: true)

        case .updateOfficial:
            if !store.isUpdatingIpList {
                tableView.reloadData()
                store.updateOfficialIpRanges()
            }

        case .resetDefaults:
            confirmResetDefaults()

        default:
            break
        }
    }

    private func presentCountryPicker(anchorIndexPath: IndexPath?) {
        let alert = UIAlertController(title: "测速国家筛选", message: nil, preferredStyle: .actionSheet)
        for option in ColoCountryMapper.selectableCountries {
            let action = UIAlertAction(title: option.displayLabel, style: .default) { [weak self] _ in
                self?.store.targetCountryCode = option.code
                self?.tableView.reloadData()
            }
            alert.addAction(action)
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        // iPad 上 actionSheet 必须以 popover 锚点呈现，否则直接 NSGenericException 崩溃。
        // 优先锚定到被点击的“测速国家筛选”单元格；不可见时回退到表格中心点。
        if let popover = alert.popoverPresentationController {
            popover.sourceView = tableView
            if let indexPath = anchorIndexPath,
               let visible = tableView.indexPathsForVisibleRows, visible.contains(indexPath) {
                popover.sourceRect = tableView.rectForRow(at: indexPath)
            } else {
                popover.sourceRect = CGRect(x: tableView.bounds.midX, y: tableView.bounds.midY, width: 1, height: 1)
            }
        }
        present(alert, animated: true, completion: nil)
    }

    private func confirmResetDefaults() {
        let alert = UIAlertController(title: "恢复默认设置", message: "将恢复所有测速参数为推荐默认值。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "恢复默认", style: .destructive) { [weak self] _ in
            self?.store.resetDefaults()
            self?.tableView.reloadData()
        })
        present(alert, animated: true, completion: nil)
    }
}

// MARK: - Switch Cell

final class LegacySwitchCell: UITableViewCell {
    private let titleLabel = UILabel()
    private let switchView = UISwitch()
    private var onToggle: ((Bool) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = LegacyTheme.card
        selectionStyle = .none

        titleLabel.font = UIFont.systemFont(ofSize: 15)
        titleLabel.textColor = LegacyTheme.textPrimary
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        switchView.onTintColor = LegacyTheme.accent
        switchView.translatesAutoresizingMaskIntoConstraints = false
        switchView.addTarget(self, action: #selector(switchChanged), for: .valueChanged)

        contentView.addSubview(titleLabel)
        contentView.addSubview(switchView)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 15),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: switchView.leadingAnchor, constant: -8),

            switchView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -15),
            switchView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, isOn: Bool, onToggle: @escaping (Bool) -> Void) {
        titleLabel.text = title
        titleLabel.textColor = LegacyTheme.textPrimary
        switchView.isOn = isOn
        self.onToggle = onToggle
    }

    @objc private func switchChanged() {
        onToggle?(switchView.isOn)
    }
}

// MARK: - Segmented Cell

final class LegacySegmentedCell: UITableViewCell {
    private let titleLabel = UILabel()
    private let segmented = UISegmentedControl()
    private var onChange: ((Int) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = LegacyTheme.card
        selectionStyle = .none

        titleLabel.font = UIFont.systemFont(ofSize: 15)
        titleLabel.textColor = LegacyTheme.textPrimary
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        segmented.tintColor = LegacyTheme.accent
        if #available(iOS 13.0, *) {
            segmented.selectedSegmentTintColor = LegacyTheme.accent
        }
        segmented.setTitleTextAttributes([NSAttributedString.Key.foregroundColor: UIColor.white], for: .normal)
        segmented.setTitleTextAttributes([NSAttributedString.Key.foregroundColor: UIColor.white], for: .selected)
        segmented.translatesAutoresizingMaskIntoConstraints = false
        segmented.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)

        contentView.addSubview(titleLabel)
        contentView.addSubview(segmented)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 15),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),

            segmented.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 10),
            segmented.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            segmented.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            segmented.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: 7),
            segmented.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -7)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, segments: [String], selectedIndex: Int, onChange: @escaping (Int) -> Void) {
        titleLabel.text = title
        segmented.removeAllSegments()
        for (index, segmentTitle) in segments.enumerated() {
            segmented.insertSegment(withTitle: segmentTitle, at: index, animated: false)
        }
        segmented.selectedSegmentIndex = selectedIndex
        self.onChange = onChange
    }

    @objc private func segmentChanged() {
        onChange?(segmented.selectedSegmentIndex)
    }
}

// MARK: - Stepper Cell

final class LegacyStepperCell: UITableViewCell {
    private let titleLabel = UILabel()
    private let valueLabel = UILabel()
    private let stepper = UIStepper()
    private var onChange: ((Int) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = LegacyTheme.card
        selectionStyle = .none

        titleLabel.font = UIFont.systemFont(ofSize: 15)
        titleLabel.textColor = LegacyTheme.textPrimary
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        valueLabel.font = LegacyTheme.monoFont(13, weight: .semibold)
        valueLabel.textColor = LegacyTheme.textSecondary
        valueLabel.textAlignment = .right
        valueLabel.translatesAutoresizingMaskIntoConstraints = false

        stepper.tintColor = LegacyTheme.accent
        stepper.translatesAutoresizingMaskIntoConstraints = false
        stepper.addTarget(self, action: #selector(stepperChanged), for: .valueChanged)

        contentView.addSubview(titleLabel)
        contentView.addSubview(valueLabel)
        contentView.addSubview(stepper)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 15),
            titleLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),

            stepper.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            stepper.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 7),
            stepper.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -7),

            valueLabel.trailingAnchor.constraint(equalTo: stepper.leadingAnchor, constant: -8),
            valueLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            valueLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, value: Int, min: Int, max: Int, step: Int, onChange: @escaping (Int) -> Void) {
        titleLabel.text = title
        valueLabel.text = "\(value)"
        stepper.minimumValue = Double(min)
        stepper.maximumValue = Double(max)
        stepper.stepValue = Double(step)
        stepper.value = Double(value)
        self.onChange = onChange
    }

    @objc private func stepperChanged() {
        let newValue = Int(stepper.value)
        valueLabel.text = "\(newValue)"
        onChange?(newValue)
    }
}

// MARK: - TextField Cell

final class LegacyTextFieldCell: UITableViewCell, UITextFieldDelegate {
    private let titleLabel = UILabel()
    private let textField = UITextField()
    private var onChange: ((String) -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = LegacyTheme.card
        selectionStyle = .none

        titleLabel.font = UIFont.systemFont(ofSize: 14)
        titleLabel.textColor = LegacyTheme.textPrimary
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        textField.font = LegacyTheme.monoFont(13)
        textField.textColor = LegacyTheme.textPrimary
        textField.textAlignment = .right
        textField.returnKeyType = .done
        textField.delegate = self
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.addTarget(self, action: #selector(editingEnded), for: .editingDidEnd)

        contentView.addSubview(titleLabel)
        contentView.addSubview(textField)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 15),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: textField.leadingAnchor, constant: -8),

            textField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -15),
            textField.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            textField.widthAnchor.constraint(equalToConstant: 130)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, text: String, placeholder: String, keyboard: UIKeyboardType, onChange: @escaping (String) -> Void) {
        titleLabel.text = title
        textField.text = text
        textField.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [NSAttributedString.Key.foregroundColor: UIColor.white.withAlphaComponent(0.32)]
        )
        textField.keyboardType = keyboard
        self.onChange = onChange
    }

    @objc private func editingEnded() {
        onChange?(textField.text ?? "")
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

// MARK: - Value Cell

final class LegacyValueCell: UITableViewCell {
    let titleLabel = UILabel()
    let detailLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = LegacyTheme.card

        titleLabel.font = UIFont.systemFont(ofSize: 15)
        titleLabel.textColor = LegacyTheme.textPrimary
        titleLabel.numberOfLines = 2
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        detailLabel.font = UIFont.systemFont(ofSize: 13)
        detailLabel.textColor = LegacyTheme.textSecondary
        detailLabel.textAlignment = .right
        detailLabel.numberOfLines = 1
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.setContentCompressionResistancePriority(UILayoutPriority(700), for: .horizontal)

        contentView.addSubview(titleLabel)
        contentView.addSubview(detailLabel)

        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 15),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 11),
            titleLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -11),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: detailLabel.leadingAnchor, constant: -8),

            detailLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -15),
            detailLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            detailLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 210)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(title: String, detail: String, showsDisclosure: Bool) {
        titleLabel.text = title
        titleLabel.textColor = LegacyTheme.textPrimary
        detailLabel.text = detail
        detailLabel.textColor = LegacyTheme.textSecondary
        selectionStyle = .default
        accessoryType = showsDisclosure ? .disclosureIndicator : .none
    }
}
