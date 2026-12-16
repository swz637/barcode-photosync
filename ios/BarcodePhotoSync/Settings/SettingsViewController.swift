import UIKit

/// 设置页
final class SettingsViewController: UIViewController {

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private lazy var hostField: UITextField = {
        let field = UITextField()
        field.placeholder = "例如 192.168.1.10"
        field.text = SettingsStore.shared.macHost
        field.keyboardType = .numbersAndPunctuation
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.borderStyle = .roundedRect
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .done
        field.addTarget(self, action: #selector(hostChanged(_:)), for: .editingChanged)
        return field
    }()

    private lazy var portField: UITextField = {
        let field = UITextField()
        field.placeholder = "\(Constants.defaultMacPort)"
        field.text = "\(SettingsStore.shared.macPort)"
        field.keyboardType = .numberPad
        field.borderStyle = .roundedRect
        field.addTarget(self, action: #selector(portChanged(_:)), for: .editingChanged)
        return field
    }()

    private let testResultLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabel
        label.numberOfLines = 2
        label.text = ""
        return label
    }()

    private lazy var testButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle("测试连接", for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        button.backgroundColor = .systemBlue
        button.setTitleColor(.white, for: .normal)
        button.layer.cornerRadius = 8
        button.heightAnchor.constraint(equalToConstant: 40).isActive = true
        button.addTarget(self, action: #selector(testConnection), for: .touchUpInside)
        return button
    }()

    private lazy var saveToAlbumSwitch = makeSwitch(SettingsStore.shared.saveToPhotoLibrary,
                                                    action: #selector(saveToAlbumChanged(_:)))
    private lazy var autoUploadSwitch = makeSwitch(SettingsStore.shared.autoUploadAfterCapture,
                                                   action: #selector(autoUploadChanged(_:)))
    private lazy var compressSwitch = makeSwitch(SettingsStore.shared.compressBeforeUpload,
                                                 action: #selector(compressChanged(_:)))
    private lazy var deleteLocalSwitch = makeSwitch(SettingsStore.shared.deleteLocalAfterUpload,
                                                    action: #selector(deleteLocalChanged(_:)))
    private lazy var autoCopySwitch = makeSwitch(SettingsStore.shared.autoCopyBarcode,
                                                 action: #selector(autoCopyChanged(_:)))

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        title = "设置"
        setupScrollView()
        buildContent()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    // MARK: - 布局基础

    private func setupScrollView() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 20
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -24),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32)
        ])
    }

    private func buildContent() {
        contentStack.addArrangedSubview(makeCard(title: "Mac 服务器", rows: [
            makeRow(title: "IP 地址", control: hostField),
            makeRow(title: "端口", control: portField),
            testButton,
            testResultLabel
        ]))

        contentStack.addArrangedSubview(makeCard(title: "拍照", rows: [
            makeRow(title: "同时保存到系统相册", control: saveToAlbumSwitch)
        ]))

        contentStack.addArrangedSubview(makeCard(title: "上传", rows: [
            makeRow(title: "拍完自动上传", control: autoUploadSwitch),
            makeRow(title: "上传前压缩（长边 \(Int(Constants.compressMaxDimension))、质量 \(Constants.jpegQuality)）",
                    control: compressSwitch),
            makeRow(title: "上传成功后删除本地副本（仅 App 内拍照）", control: deleteLocalSwitch)
        ]))

        contentStack.addArrangedSubview(makeCard(title: "扫码", rows: [
            makeRow(title: "识别后自动复制到剪贴板", control: autoCopySwitch)
        ]))

        let shortcutHint = UILabel()
        shortcutHint.text = "快捷指令上传的照片，上传成功后会删除 App 内的本地副本，系统相册原图不受影响。\n配置步骤：快捷指令 App → 新建 → 添加「拍照」→ 添加「上传照片到 Mac」，把照片作为输入。"
        shortcutHint.font = .systemFont(ofSize: 12)
        shortcutHint.textColor = .secondaryLabel
        shortcutHint.numberOfLines = 0

        let openShortcutsButton = UIButton(type: .system)
        openShortcutsButton.setTitle("打开快捷指令", for: .normal)
        openShortcutsButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        openShortcutsButton.backgroundColor = .secondarySystemBackground
        openShortcutsButton.setTitleColor(.label, for: .normal)
        openShortcutsButton.layer.cornerRadius = 8
        openShortcutsButton.heightAnchor.constraint(equalToConstant: 40).isActive = true
        openShortcutsButton.addTarget(self, action: #selector(openShortcuts), for: .touchUpInside)

        contentStack.addArrangedSubview(makeCard(title: "快捷指令", rows: [shortcutHint, openShortcutsButton]))

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let aboutLabel = UILabel()
        aboutLabel.text = "版本 \(version)\n需 iPhone 与 Mac 连接同一 Wi-Fi；Mac 端接收脚本需保持运行。"
        aboutLabel.font = .systemFont(ofSize: 12)
        aboutLabel.textColor = .secondaryLabel
        aboutLabel.numberOfLines = 0

        contentStack.addArrangedSubview(makeCard(title: "关于", rows: [aboutLabel]))
    }

    // MARK: - 组件工厂

    private func makeCard(title: String, rows: [UIView]) -> UIView {
        let card = UIView()
        card.backgroundColor = .secondarySystemGroupedBackground
        card.layer.cornerRadius = 12

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .secondaryLabel

        let stack = UIStackView(arrangedSubviews: [titleLabel] + rows)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])
        return card
    }

    private func makeRow(title: String, control: UIView) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 14)
        label.textColor = .label
        label.numberOfLines = 0
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [label, control])
        stack.axis = .horizontal
        stack.spacing = 12
        stack.alignment = .center

        if let control = control as? UITextField {
            control.widthAnchor.constraint(equalToConstant: 160).isActive = true
        }
        if let control = control as? UISwitch {
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        return stack
    }

    private func makeSwitch(_ isOn: Bool, action: Selector) -> UISwitch {
        let control = UISwitch()
        control.isOn = isOn
        control.addTarget(self, action: action, for: .valueChanged)
        return control
    }

    // MARK: - 交互

    @objc private func hostChanged(_ field: UITextField) {
        SettingsStore.shared.macHost = field.text ?? ""
        testResultLabel.text = ""
    }

    @objc private func portChanged(_ field: UITextField) {
        if let text = field.text, let port = Int(text), port > 0, port <= 65535 {
            SettingsStore.shared.macPort = port
        } else if (field.text ?? "").isEmpty {
            SettingsStore.shared.macPort = Constants.defaultMacPort
        }
        testResultLabel.text = ""
    }

    @objc private func saveToAlbumChanged(_ control: UISwitch) {
        SettingsStore.shared.saveToPhotoLibrary = control.isOn
    }

    @objc private func autoUploadChanged(_ control: UISwitch) {
        SettingsStore.shared.autoUploadAfterCapture = control.isOn
    }

    @objc private func compressChanged(_ control: UISwitch) {
        SettingsStore.shared.compressBeforeUpload = control.isOn
    }

    @objc private func deleteLocalChanged(_ control: UISwitch) {
        SettingsStore.shared.deleteLocalAfterUpload = control.isOn
    }

    @objc private func autoCopyChanged(_ control: UISwitch) {
        SettingsStore.shared.autoCopyBarcode = control.isOn
    }

    @objc private func testConnection() {
        view.endEditing(true)
        SettingsStore.shared.macHost = hostField.text ?? ""
        if let text = portField.text, let port = Int(text), port > 0 {
            SettingsStore.shared.macPort = port
        }

        guard let baseURL = SettingsStore.shared.baseURL else {
            testResultLabel.text = "请先填写有效的 IP 地址"
            testResultLabel.textColor = .systemRed
            return
        }

        testResultLabel.text = "正在测试…"
        testResultLabel.textColor = .secondaryLabel
        testButton.isEnabled = false

        UploadService.shared.ping(baseURL: baseURL) { [weak self] result in
            guard let self else { return }
            self.testButton.isEnabled = true
            switch result {
            case .success:
                self.testResultLabel.text = "连接成功"
                self.testResultLabel.textColor = .systemGreen
            case .failure(let error):
                self.testResultLabel.text = "连接失败：\(error.localizedDescription)"
                self.testResultLabel.textColor = .systemRed
            }
        }
    }

    @objc private func openShortcuts() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }
}
