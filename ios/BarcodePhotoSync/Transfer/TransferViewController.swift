import UIKit

/// 传输页：Apple Music「资料库」风格的照片同步队列。
final class TransferViewController: UIViewController {

    private let store = PhotoQueueStore.shared
    private var tasks: [PhotoTask] = []
    private var progressByID: [String: Double] = [:]

    private let heroView: AMGradientView = {
        let view = AMGradientView(colors: AMTheme.heroGradient,
                                  startPoint: CGPoint(x: 0, y: 0),
                                  endPoint: CGPoint(x: 1, y: 1))
        view.layer.cornerRadius = 26
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let heroEyebrowLabel: UILabel = {
        let label = UILabel()
        label.text = "拍摄队列"
        label.font = .systemFont(ofSize: 12, weight: .bold)
        label.textColor = UIColor.white.withAlphaComponent(0.78)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let heroTitleLabel: UILabel = {
        let label = UILabel()
        label.text = "准备同步"
        label.font = AMTheme.displayFont(30)
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let statusLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = UIColor.white.withAlphaComponent(0.82)
        label.numberOfLines = 3
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let heroIconView: UIImageView = {
        let view = UIImageView(image: AMButton.image("arrow.up.circle.fill", pointSize: 62, weight: .semibold))
        view.tintColor = UIColor.white.withAlphaComponent(0.23)
        view.contentMode = .scaleAspectFit
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let sectionLabel: UILabel = {
        let label = UILabel()
        label.text = "最近拍摄"
        label.textColor = AMTheme.textPrimary
        label.font = AMTheme.sectionFont(22)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    private let emptyIconView: AMGradientView = {
        let view = AMGradientView(colors: AMTheme.heroGradient)
        view.layer.cornerRadius = 28
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let emptyIcon: UIImageView = {
        let view = UIImageView(image: AMButton.image("photo.on.rectangle.angled", pointSize: 38, weight: .semibold))
        view.tintColor = .white
        view.contentMode = .scaleAspectFit
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let emptyTitleLabel: UILabel = {
        let label = UILabel()
        label.text = "还没有待传内容"
        label.textColor = AMTheme.textPrimary
        label.font = AMTheme.sectionFont(22)
        label.textAlignment = .center
        return label
    }()

    private let emptySubtitleLabel: UILabel = {
        let label = UILabel()
        label.text = "拍一组照片，点「开始新组」后按组上传到同一个文件夹"
        label.textColor = AMTheme.textSecondary
        label.font = .systemFont(ofSize: 14)
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }()

    private lazy var emptyStateView: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [emptyIconView, emptyTitleLabel, emptySubtitleLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.setCustomSpacing(18, after: emptyIconView)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var uploadAllButton: UIButton = {
        let button = AMButton.primary(title: "全部上传", symbol: "arrow.up.circle.fill", height: 48)
        button.addTarget(self, action: #selector(uploadAllTapped), for: .touchUpInside)
        return button
    }()

    private lazy var clearCompletedButton: UIButton = {
        let button = AMButton.secondary(title: "清空已完成", symbol: "trash", height: 48)
        button.addTarget(self, action: #selector(clearCompletedTapped), for: .touchUpInside)
        return button
    }()

    private lazy var bottomButtons: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [uploadAllButton, clearCompletedButton])
        stack.axis = .horizontal
        stack.spacing = 12
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AMTheme.background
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
        emptyIconView.addSubview(emptyIcon)
        [heroEyebrowLabel, heroTitleLabel, statusLabel, heroIconView].forEach { heroView.addSubview($0) }
        [heroView, sectionLabel, tableView, emptyStateView, bottomButtons].forEach { view.addSubview($0) }

        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(TransferCell.self, forCellReuseIdentifier: TransferCell.reuseID)
        tableView.rowHeight = 88
        tableView.backgroundColor = AMTheme.background
        tableView.separatorStyle = .singleLine
        tableView.separatorColor = AMTheme.separator
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 92, bottom: 0, right: 18)
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 92, right: 0)
        tableView.sectionHeaderHeight = 0
        tableView.sectionFooterHeight = 0
        tableView.sectionHeaderTopPadding = 0
        tableView.showsVerticalScrollIndicator = false
        tableView.tableHeaderView = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 0.01))
        tableView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            heroView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            heroView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            heroView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            heroView.heightAnchor.constraint(equalToConstant: 148),

            heroEyebrowLabel.topAnchor.constraint(equalTo: heroView.topAnchor, constant: 16),
            heroEyebrowLabel.leadingAnchor.constraint(equalTo: heroView.leadingAnchor, constant: 18),
            heroEyebrowLabel.trailingAnchor.constraint(lessThanOrEqualTo: heroIconView.leadingAnchor, constant: -10),

            heroTitleLabel.topAnchor.constraint(equalTo: heroEyebrowLabel.bottomAnchor, constant: 3),
            heroTitleLabel.leadingAnchor.constraint(equalTo: heroEyebrowLabel.leadingAnchor),
            heroTitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: heroIconView.leadingAnchor, constant: -10),

            heroIconView.trailingAnchor.constraint(equalTo: heroView.trailingAnchor, constant: -18),
            heroIconView.centerYAnchor.constraint(equalTo: heroView.centerYAnchor),
            heroIconView.widthAnchor.constraint(equalToConstant: 72),
            heroIconView.heightAnchor.constraint(equalToConstant: 72),

            statusLabel.leadingAnchor.constraint(equalTo: heroEyebrowLabel.leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: heroIconView.leadingAnchor, constant: -10),
            statusLabel.topAnchor.constraint(equalTo: heroTitleLabel.bottomAnchor, constant: 8),
            statusLabel.bottomAnchor.constraint(lessThanOrEqualTo: heroView.bottomAnchor, constant: -14),

            sectionLabel.topAnchor.constraint(equalTo: heroView.bottomAnchor, constant: 22),
            sectionLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
            sectionLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22),

            tableView.topAnchor.constraint(equalTo: sectionLabel.bottomAnchor, constant: 7),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyIconView.widthAnchor.constraint(equalToConstant: 112),
            emptyIconView.heightAnchor.constraint(equalToConstant: 112),
            emptyIcon.centerXAnchor.constraint(equalTo: emptyIconView.centerXAnchor),
            emptyIcon.centerYAnchor.constraint(equalTo: emptyIconView.centerYAnchor),
            emptyIcon.widthAnchor.constraint(equalToConstant: 52),
            emptyIcon.heightAnchor.constraint(equalToConstant: 52),

            emptyStateView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyStateView.centerYAnchor.constraint(equalTo: tableView.centerYAnchor),
            emptyStateView.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 30),
            emptyStateView.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -30),

            bottomButtons.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            bottomButtons.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            bottomButtons.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10)
        ])
    }

    // MARK: - 刷新

    @objc private func reload() {
        tasks = store.all()
        progressByID = progressByID.filter { id, _ in tasks.contains { $0.id == id } }
        tableView.reloadData()
        emptyStateView.isHidden = !tasks.isEmpty
        emptySubtitleLabel.text = SettingsStore.shared.captureGroupingEnabled
            ? "拍一组照片，点「开始新组」后按组上传到同一个文件夹"
            : "拍照后自动逐张上传，可在「拍照」页开启分组拍照"
        bottomButtons.isHidden = tasks.isEmpty
        uploadAllButton.isEnabled = tasks.contains { $0.status == .waiting || $0.status == .failed }
        clearCompletedButton.isEnabled = tasks.contains { $0.status == .success }
        updateHeroSummary()
        updateStatusLabel()
    }

    private func updateHeroSummary() {
        let pending = tasks.filter { $0.status == .waiting || $0.status == .uploading }.count
        let collecting = tasks.filter { $0.status == .collecting }.count
        heroEyebrowLabel.text = "拍摄队列 · \(tasks.count) 个项目"
        if tasks.isEmpty {
            heroTitleLabel.text = "准备同步"
        } else if pending > 0 {
            heroTitleLabel.text = "\(pending) 张待上传"
        } else if collecting > 0 {
            heroTitleLabel.text = "\(collecting) 张组内待完成"
        } else {
            heroTitleLabel.text = "全部已同步"
        }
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
        let normalColor = UIColor.white.withAlphaComponent(0.84)
        guard settings.isConfigured else {
            statusLabel.text = "未配置 Mac 地址，请到「设置」填写 IP 与端口"
            statusLabel.textColor = AMTheme.onHeroWarning
            return
        }
        let address = "\(settings.macHost):\(settings.macPort)"
        if TransferManager.shared.isNetworkAvailable {
            statusLabel.text = "目标：\(address) · 网络可用"
            statusLabel.textColor = normalColor
        } else {
            statusLabel.text = "目标：\(address) · 当前无网络"
            statusLabel.textColor = AMTheme.onHeroWarning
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
            cell.backgroundColor = AMTheme.surface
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
        delete.backgroundColor = AMTheme.danger

        var actions: [UIContextualAction] = [delete]

        if task.status == .failed || task.status == .waiting {
            let retry = UIContextualAction(style: .normal, title: "重试") { _, _, completion in
                TransferManager.shared.upload(id: task.id)
                completion(true)
            }
            retry.backgroundColor = AMTheme.accent
            actions.insert(retry, at: 0)
        }

        let configuration = UISwipeActionsConfiguration(actions: actions)
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
}
