import UIKit

/// iOS 12.0–15.x 历史测速记录页（可展开批次 + 点击复制 IP + 滑动删除）
final class LegacyHistoryViewController: UITableViewController {

    private let store: SpeedTestStore
    private var expandedBatchIDs: Set<UUID> = []

    private enum HistoryRow {
        case header(HistoryBatch)
        case result(HistoryBatch, SpeedTestResult)
    }

    private let headerCellID = "LegacyHistoryHeaderCell"
    private let resultCellID = "LegacyHistoryResultCell"

    init(store: SpeedTestStore) {
        self.store = store
        super.init(style: .grouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "历史记录"
        tableView.backgroundColor = LegacyTheme.background
        tableView.separatorColor = UIColor.white.withAlphaComponent(0.12)
        tableView.cellLayoutMarginsFollowReadableWidth = true
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.register(LegacyHistoryHeaderCell.self, forCellReuseIdentifier: headerCellID)
        tableView.register(LegacyHistoryResultCell.self, forCellReuseIdentifier: resultCellID)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "清空", style: .plain, target: self, action: #selector(clearHistory))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            LegacyTheme.configureNavigationBar(nav.navigationBar)
        }
        refreshScreen()
    }

    private var rows: [HistoryRow] {
        var items: [HistoryRow] = []
        for batch in store.historyBatches {
            items.append(.header(batch))
            if expandedBatchIDs.contains(batch.id) {
                for result in batch.results {
                    items.append(.result(batch, result))
                }
            }
        }
        return items
    }

    private func refreshScreen() {
        let isEmpty = store.historyBatches.isEmpty
        navigationItem.rightBarButtonItem?.isEnabled = !isEmpty

        if isEmpty {
            let label = UILabel(frame: tableView.bounds)
            label.text = "暂无历史测速记录"
            label.textAlignment = .center
            label.font = UIFont.systemFont(ofSize: 15)
            label.textColor = LegacyTheme.textSecondary
            label.backgroundColor = UIColor.clear
            tableView.backgroundView = label
            tableView.separatorStyle = .none
        } else {
            tableView.backgroundView = nil
            tableView.separatorStyle = .singleLine
        }
        tableView.reloadData()
    }

    @objc private func clearHistory() {
        let alert = UIAlertController(title: "清空历史记录", message: "将删除全部历史测速批次。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "清空", style: .destructive) { [weak self] _ in
            self?.expandedBatchIDs.removeAll()
            self?.store.clearHistory()
            self?.refreshScreen()
        })
        present(alert, animated: true, completion: nil)
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return rows.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return store.historyBatches.isEmpty ? nil : "共 \(store.historyBatches.count) 个测速批次"
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.textColor = LegacyTheme.textSecondary
            header.contentView.backgroundColor = UIColor.clear
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = rows[indexPath.row]

        switch item {
        case .header(let batch):
            let cell = tableView.dequeueReusableCell(withIdentifier: headerCellID, for: indexPath) as! LegacyHistoryHeaderCell
            let isExpanded = expandedBatchIDs.contains(batch.id)
            cell.configure(batch: batch, isExpanded: isExpanded)
            return cell

        case .result(_, let result):
            let cell = tableView.dequeueReusableCell(withIdentifier: resultCellID, for: indexPath) as! LegacyHistoryResultCell
            cell.configure(result: result)
            return cell
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = rows[indexPath.row]

        switch item {
        case .header(let batch):
            if expandedBatchIDs.contains(batch.id) {
                expandedBatchIDs.remove(batch.id)
            } else {
                expandedBatchIDs.insert(batch.id)
            }
            tableView.reloadData()

        case .result(_, let result):
            store.copyIp(result.ipAddress)
        }
    }

    override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let item = rows[indexPath.row]
        guard case .header(let batch) = item else { return nil }

        let action = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, completion in
            self?.expandedBatchIDs.remove(batch.id)
            self?.store.deleteHistoryBatch(batch)
            self?.refreshScreen()
            completion(true)
        }
        action.backgroundColor = LegacyTheme.red
        return UISwipeActionsConfiguration(actions: [action])
    }
}

// MARK: - History Header Cell

final class LegacyHistoryHeaderCell: UITableViewCell {
    private let dateLabel = UILabel()
    private let summaryLabel = UILabel()
    private let chevronLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = LegacyTheme.card

        dateLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        dateLabel.textColor = LegacyTheme.textPrimary
        dateLabel.numberOfLines = 1

        summaryLabel.font = UIFont.systemFont(ofSize: 11)
        summaryLabel.textColor = LegacyTheme.textSecondary
        summaryLabel.numberOfLines = 1

        chevronLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        chevronLabel.textColor = LegacyTheme.textSecondary
        chevronLabel.textAlignment = .center
        chevronLabel.translatesAutoresizingMaskIntoConstraints = false
        chevronLabel.widthAnchor.constraint(equalToConstant: 22).isActive = true

        let textStack = UIStackView(arrangedSubviews: [dateLabel, summaryLabel])
        textStack.axis = .vertical
        textStack.spacing = 3

        let rowStack = UIStackView(arrangedSubviews: [textStack, chevronLabel])
        rowStack.axis = .horizontal
        rowStack.spacing = 8
        rowStack.alignment = .center
        rowStack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(rowStack)
        NSLayoutConstraint.activate([
            rowStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 15),
            rowStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            rowStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 11),
            rowStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -11)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(batch: HistoryBatch, isExpanded: Bool) {
        dateLabel.text = batch.formattedDate
        if let best = batch.bestResult {
            summaryLabel.text = "共 \(batch.results.count) 个 · 最佳 \(best.countryFlag) \(best.ipAddress) (\(String(format: "%.2f MB/s", best.downloadSpeed)))"
        } else {
            summaryLabel.text = "共 \(batch.results.count) 个"
        }
        chevronLabel.text = isExpanded ? "▾" : "▸"
    }
}

// MARK: - History Result Cell

final class LegacyHistoryResultCell: UITableViewCell {
    private let flagLabel = UILabel()
    private let ipLabel = UILabel()
    private let detailLabel = UILabel()
    private let speedLabel = UILabel()
    private let latencyLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = LegacyTheme.card

        flagLabel.font = UIFont.systemFont(ofSize: 18)
        flagLabel.setContentHuggingPriority(.required, for: .horizontal)

        ipLabel.font = LegacyTheme.monoFont(13)
        ipLabel.textColor = LegacyTheme.textPrimary
        ipLabel.numberOfLines = 1
        ipLabel.adjustsFontSizeToFitWidth = true
        ipLabel.minimumScaleFactor = 0.5

        detailLabel.font = UIFont.systemFont(ofSize: 11)
        detailLabel.textColor = LegacyTheme.textSecondary
        detailLabel.numberOfLines = 1

        speedLabel.font = LegacyTheme.monoFont(12, weight: .semibold)
        speedLabel.textColor = LegacyTheme.accent
        speedLabel.textAlignment = .right

        latencyLabel.font = LegacyTheme.monoFont(11)
        latencyLabel.textColor = LegacyTheme.textSecondary
        latencyLabel.textAlignment = .right

        let middleStack = UIStackView(arrangedSubviews: [ipLabel, detailLabel])
        middleStack.axis = .vertical
        middleStack.spacing = 2

        let rightStack = UIStackView(arrangedSubviews: [speedLabel, latencyLabel])
        rightStack.axis = .vertical
        rightStack.spacing = 2
        rightStack.alignment = .trailing

        let rowStack = UIStackView(arrangedSubviews: [flagLabel, middleStack, rightStack])
        rowStack.axis = .horizontal
        rowStack.spacing = 8
        rowStack.alignment = .center
        rowStack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(rowStack)
        NSLayoutConstraint.activate([
            rowStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 15),
            rowStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -15),
            rowStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            rowStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(result: SpeedTestResult) {
        flagLabel.text = result.countryFlag
        ipLabel.text = result.ipAddress
        detailLabel.text = "\(result.regionCode) · \(result.countryName)"
        speedLabel.text = String(format: "%.2f MB/s", result.downloadSpeed)
        latencyLabel.text = String(format: "%.1f ms", result.avgLatency)
    }
}
