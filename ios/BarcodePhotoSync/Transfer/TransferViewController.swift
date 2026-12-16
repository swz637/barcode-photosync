import UIKit

/// 传输页：队列、进度、重试、删除
final class TransferViewController: UIViewController {

    private let store = PhotoQueueStore.shared
    private var tasks: [PhotoTask] = []
    private var progressByID: [String: Double] = [:]

    private let statusLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 13)
        label.textColor = .secondaryLabel
        label.numberOfLines = 2
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel: UILabel = {
        let label = UILabel()
        label.text = "暂无待传照片"
        label.textColor = .secondaryLabel
        label.font = .systemFont(ofSize: 15)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var uploadAllButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle("全部上传", for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.backgroundColor = .systemGreen
        button.layer.cornerRadius = 10
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        button.addTarget(self, action: #selector(uploadAllTapped), for: .touchUpInside)
        return button
    }()

    private lazy var clearCompletedButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle("清空已完成", for: .normal)
        button.setTitleColor(.label, for: .normal)
        button.backgroundColor = .secondarySystemBackground
        button.layer.cornerRadius = 10
        button.titleLabel?.font = .systemFont(ofSize: 15)
        button.addTarget(self, action: #selector(clearCompletedTapped), for: .touchUpInside)
        return button
    }()

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "传输"
        setupUI()
        reload()

        NotificationCenter.default.addObserver(self, selector: #selector(reload),
                                               name: PhotoQueueStore.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(connectionChanged),
                                               name: TransferManager.connectionDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(progressChanged(_:)),
                                               name: TransferManager.progressDidChangeNotification, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        reload()
    }

    // MARK: - UI

    private func setupUI() {
        let container = UIStackView()
        container.axis = .vertical
        container.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(container)

        let header = UIView()
        header.backgroundColor = .secondarySystemBackground
        header.addSubview(statusLabel)

        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(TransferCell.self, forCellReuseIdentifier: TransferCell.reuseID)
        tableView.rowHeight = 84
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 84, bottom: 0, right: 0)
        tableView.backgroundColor = .systemBackground

        let bottomBar = UIView()
        bottomBar.backgroundColor = .systemBackground
        let buttons = UIStackView(arrangedSubviews: [uploadAllButton, clearCompletedButton])
        buttons.axis = .horizontal
        buttons.spacing = 12
        buttons.distribution = .fillEqually
        buttons.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.addSubview(buttons)

        [header, tableView, bottomBar].forEach { container.addArrangedSubview($0) }

        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            container.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            container.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            header.heightAnchor.constraint(equalToConstant: 44),
            statusLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
            statusLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            bottomBar.heightAnchor.constraint(equalToConstant: 60),
            buttons.leadingAnchor.constraint(equalTo: bottomBar.leadingAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: bottomBar.trailingAnchor, constant: -16),
            buttons.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 8),
            buttons.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -8),

            emptyLabel.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: tableView.centerYAnchor)
        ])
    }

    // MARK: - 刷新

    @objc private func reload() {
        tasks = store.all()
        progressByID = progressByID.filter { id, _ in tasks.contains { $0.id == id } }
        tableView.reloadData()
        emptyLabel.isHidden = !tasks.isEmpty
        uploadAllButton.isEnabled = !tasks.isEmpty
        clearCompletedButton.isEnabled = tasks.contains { $0.status == .success }
        updateStatusLabel()
    }

    @objc private func connectionChanged() {
        updateStatusLabel()
    }

    @objc private func progressChanged(_ notification: Notification) {
        guard let id = notification.object as? String,
              let progress = notification.userInfo?["progress"] as? Double else { return }
        progressByID[id] = progress
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        if let cell = tableView.cellForRow(at: IndexPath(row: index, section: 0)) as? TransferCell {
            cell.updateProgress(progress)
        }
    }

    private func updateStatusLabel() {
        let settings = SettingsStore.shared
        guard settings.isConfigured else {
            statusLabel.text = "未配置 Mac 地址，请到「设置」填写 IP 与端口"
            statusLabel.textColor = .systemOrange
            return
        }
        let address = "\(settings.macHost):\(settings.macPort)"
        if TransferManager.shared.isNetworkAvailable {
            statusLabel.text = "目标：\(address) · 网络可用"
            statusLabel.textColor = .secondaryLabel
        } else {
            statusLabel.text = "目标：\(address) · 当前无网络"
            statusLabel.textColor = .systemRed
        }
    }

    // MARK: - 操作

    @objc private func uploadAllTapped() {
        guard SettingsStore.shared.isConfigured else {
            Toast.show("请先在设置中填写 Mac 地址", in: view)
            return
        }
        TransferManager.shared.uploadAll()
    }

    @objc private func clearCompletedTapped() {
        let alert = UIAlertController(title: "清空已完成记录？",
                                      message: "仅删除记录与缩略图，不影响 Mac 上已保存的照片",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "清空", style: .destructive) { [weak self] _ in
            PhotoQueueStore.shared.clearCompleted()
            self?.progressByID.removeAll()
        })
        present(alert, animated: true)
    }
}

// MARK: - UITableViewDataSource / Delegate

extension TransferViewController: UITableViewDataSource, UITableViewDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        tasks.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: TransferCell.reuseID, for: indexPath)
        if let cell = cell as? TransferCell {
            let task = tasks[indexPath.row]
            cell.configure(with: task)
            if task.status == .uploading {
                cell.updateProgress(progressByID[task.id] ?? 0)
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let task = tasks[indexPath.row]
        let controller = PhotoPreviewViewController(task: task)
        let nav = UINavigationController(rootViewController: controller)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    func tableView(_ tableView: UITableView,
                   trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let task = tasks[indexPath.row]

        let delete = UIContextualAction(style: .destructive, title: "删除") { _, _, completion in
            PhotoQueueStore.shared.remove(ids: [task.id], deleteFiles: true)
            completion(true)
        }

        var actions: [UIContextualAction] = [delete]

        if task.status == .failed || task.status == .waiting {
            let retry = UIContextualAction(style: .normal, title: "重试") { _, _, completion in
                TransferManager.shared.upload(id: task.id)
                completion(true)
            }
            retry.backgroundColor = .systemBlue
            actions.insert(retry, at: 0)
        }

        let configuration = UISwipeActionsConfiguration(actions: actions)
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
}
