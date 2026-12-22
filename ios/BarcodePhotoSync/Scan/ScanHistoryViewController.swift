import UIKit

/// 扫码历史列表：Apple Music 资料库风格。
final class ScanHistoryViewController: UITableViewController {

    private var items: [String] = []

    init() {
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "扫码历史"
        view.backgroundColor = AMTheme.background
        tableView.backgroundColor = AMTheme.background
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")
        tableView.rowHeight = 64
        tableView.separatorColor = AMTheme.separator
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 56, bottom: 0, right: 18)

        let closeItem = UIBarButtonItem(barButtonSystemItem: .close,
                                        target: self,
                                        action: #selector(close))
        closeItem.tintColor = AMTheme.textPrimary
        navigationItem.leftBarButtonItem = closeItem
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "清空",
                                                            style: .plain,
                                                            target: self,
                                                            action: #selector(clearAll))
        navigationItem.rightBarButtonItem?.tintColor = AMTheme.accentBright

        reload()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(reload),
                                               name: ScanHistoryStore.didChangeNotification,
                                               object: nil)
    }

    @objc private func reload() {
        items = ScanHistoryStore.shared.all()
        navigationItem.rightBarButtonItem?.isEnabled = !items.isEmpty
        tableView.reloadData()
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    @objc private func clearAll() {
        let alert = UIAlertController(title: "确认清空历史记录？", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "清空", style: .destructive) { _ in
            ScanHistoryStore.shared.clear()
        })
        present(alert, animated: true)
    }

    // MARK: - UITableViewDataSource

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.isEmpty ? 1 : items.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell", for: indexPath)
        cell.backgroundColor = AMTheme.surface
        cell.tintColor = AMTheme.accentBright

        if items.isEmpty {
            cell.imageView?.image = nil
            cell.textLabel?.text = "暂无扫码记录"
            cell.textLabel?.textColor = AMTheme.textSecondary
            cell.textLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            cell.selectionStyle = .none
            cell.accessoryType = .none
        } else {
            cell.imageView?.image = AMButton.image("barcode", pointSize: 20)
            cell.imageView?.tintColor = AMTheme.accentBright
            cell.textLabel?.text = items[indexPath.row]
            cell.textLabel?.textColor = AMTheme.textPrimary
            cell.textLabel?.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
            cell.textLabel?.lineBreakMode = .byTruncatingMiddle
            cell.selectionStyle = .default
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !items.isEmpty else { return }

        let code = items[indexPath.row]
        UIPasteboard.general.string = code
        let alert = UIAlertController(title: "已复制", message: code, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "确定", style: .default))
        present(alert, animated: true)
    }
}
