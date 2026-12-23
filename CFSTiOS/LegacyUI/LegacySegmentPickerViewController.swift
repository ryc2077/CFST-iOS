import UIKit

/// iOS 12.0–15.x 指定网段多选页
final class LegacySegmentPickerViewController: UITableViewController {

    private let store: SpeedTestStore
    private let cellID = "LegacySegmentCell"

    init(store: SpeedTestStore) {
        self.store = store
        super.init(style: .grouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "选择网段 (\(store.selectedSpecifiedIpSegments.count))"
        tableView.backgroundColor = LegacyTheme.background
        tableView.separatorColor = UIColor.white.withAlphaComponent(0.12)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: cellID)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "清空", style: .plain, target: self, action: #selector(clearSelection))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            LegacyTheme.configureNavigationBar(nav.navigationBar)
        }
        tableView.reloadData()
    }

    @objc private func clearSelection() {
        store.selectedSpecifiedIpSegments.removeAll()
        updateTitle()
        tableView.reloadData()
    }

    private func updateTitle() {
        title = "选择网段 (\(store.selectedSpecifiedIpSegments.count))"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return store.availableIpSegments.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellID, for: indexPath)
        let segment = store.availableIpSegments[indexPath.row]
        let isSelected = store.selectedSpecifiedIpSegments.contains(segment)

        cell.backgroundColor = LegacyTheme.card
        cell.textLabel?.text = segment
        cell.textLabel?.textColor = LegacyTheme.textPrimary
        cell.textLabel?.font = LegacyTheme.monoFont(14)
        cell.accessoryType = isSelected ? .checkmark : .none
        cell.tintColor = LegacyTheme.accent
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < store.availableIpSegments.count else { return }
        let segment = store.availableIpSegments[indexPath.row]
        if store.selectedSpecifiedIpSegments.contains(segment) {
            store.selectedSpecifiedIpSegments.remove(segment)
        } else {
            store.selectedSpecifiedIpSegments.insert(segment)
        }
        updateTitle()
        tableView.reloadRows(at: [indexPath], with: .none)
    }
}
