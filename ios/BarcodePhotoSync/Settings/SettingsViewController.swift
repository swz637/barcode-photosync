import UIKit

/// 设置页：Apple Music 浅色风格渐变头图 + 白底圆角资料库卡片。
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
        field.addTarget(self, action: #selector(portChanged(_:)), for: .editingChanged)
        return field
    }()

    private let testResultLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = AMTheme.textSecondary
        label.numberOfLines = 2
        label.text = ""
        return label
    }()

    private lazy var testButton: UIButton = {
        let button = AMButton.primary(title: "测试连接", symbol: "network", height: 46)
        button.addTarget(self, action: #selector(testConnection), for: .touchUpInside)
        return button
    }()

    private lazy var compressSwitch = makeSwitch(SettingsStore.shared.compressBeforeUpload,
                                                 action: #selector(compressChanged(_:)))
    private lazy var captureGroupingSwitch = makeSwitch(SettingsStore.shared.captureGroupingEnabled,
                                                        action: #selector(captureGroupingChanged(_:)))
    private lazy var deleteLocalSwitch = makeSwitch(SettingsStore.shared.deleteLocalAfterUpload,
                                                    action: #selector(deleteLocalChanged(_:)))
    private lazy var autoCopySwitch = makeSwitch(SettingsStore.shared.autoCopyBarcode,
                                                 action: #selector(autoCopyChanged(_:)))

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AMTheme.background
        title = "设置"
        setupScrollView()
        styleFields()
        buildContent()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        captureGroupingSwitch.isOn = SettingsStore.shared.captureGroupingEnabled
    }

    // MARK: - 布局基础

    private func setupScrollView() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.showsVerticalScrollIndicator = false
        scrollView.keyboardDismissMode = .interactive
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 22
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 10),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 18),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -18),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -30),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -36)
        ])
    }

    private func styleFields() {
        [hostField, portField].forEach { field in
            field.borderStyle = .none
            field.backgroundColor = AMTheme.field
            field.textColor = AMTheme.textPrimary
            field.font = .systemFont(ofSize: 15, weight: .medium)
            field.tintColor = AMTheme.accentBright
            field.layer.cornerRadius = 12
            field.layer.cornerCurve = .continuous
            field.layer.borderWidth = 1
            field.layer.borderColor = AMTheme.separator.cgColor
            field.attributedPlaceholder = NSAttributedString(
                string: field.placeholder ?? "",
                attributes: [
                    .foregroundColor: AMTheme.textTertiary,
                    .font: UIFont.systemFont(ofSize: 15)
                ]
            )
            let padding = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
            field.leftView = padding
            field.leftViewMode = .always
            field.heightAnchor.constraint(equalToConstant: 42).isActive = true
            field.translatesAutoresizingMaskIntoConstraints = false
        }
    }

    private func buildContent() {
        contentStack.addArrangedSubview(makeHero())

        contentStack.addArrangedSubview(makeCard(title: "Mac 服务器", rows: [
            makeRow(title: "IP 地址", control: hostField),
            makeRow(title: "端口", control: portField),
            testButton,
            testResultLabel
        ]))

        let cameraInfo = makeInfoLabel("拍照固定 4:3 画幅，可切换超广角、广角、长焦和前置镜头，并支持自动、开启、关闭闪光灯。\n相机成片保留原始 JPEG，不做缩放或二次压缩。\n分组拍照默认关闭，照片会逐张直接上传；开启后照片先进入当前组，点「开始新组」时才按组上传到同一个文件夹。")
        let openCameraButton = AMButton.secondary(title: "前往拍照", symbol: "camera.fill", height: 46)
        openCameraButton.addTarget(self, action: #selector(openCamera), for: .touchUpInside)
        contentStack.addArrangedSubview(makeCard(title: "相机", rows: [
            makeRow(title: "分组拍照（默认关闭）", control: captureGroupingSwitch),
            cameraInfo,
            openCameraButton
        ]))

        let uploadInfo = makeInfoLabel("相册导入和快捷指令默认直接上传原文件：保留原文件名和原格式，不重新编码。\n开启压缩后才转为 JPEG（文件名扩展名改为 .jpg）。")
        contentStack.addArrangedSubview(makeCard(title: "上传", rows: [
            uploadInfo,
            makeRow(title: "相册导入 / 快捷指令压缩图片（默认关闭，长边 \(Int(Constants.compressMaxDimension))、质量 \(Constants.jpegQuality)）",
                    control: compressSwitch),
            makeRow(title: "上传成功后删除 App 内本地副本", control: deleteLocalSwitch)
        ]))

        contentStack.addArrangedSubview(makeCard(title: "扫码", rows: [
            makeRow(title: "识别后自动复制到剪贴板", control: autoCopySwitch)
        ]))

        let shortcutHint = makeInfoLabel("快捷指令上传的照片，上传成功后会删除 App 内的本地副本，系统相册原图不受影响。\n配置步骤：快捷指令 App → 新建 → 添加「拍照」→ 添加「上传照片到 Mac」，把照片作为输入。")
        let openShortcutsButton = AMButton.secondary(title: "打开快捷指令", height: 46)
        openShortcutsButton.addTarget(self, action: #selector(openShortcuts), for: .touchUpInside)
        contentStack.addArrangedSubview(makeCard(title: "快捷指令", rows: [shortcutHint, openShortcutsButton]))

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let aboutLabel = makeInfoLabel("版本 \(version)\n需 iPhone 与 Mac 连接同一 Wi-Fi；Mac 端接收脚本需保持运行。")
        contentStack.addArrangedSubview(makeCard(title: "关于", rows: [aboutLabel]))
    }

    // MARK: - 组件工厂

    private func makeHero() -> UIView {
        let hero = AMGradientView(colors: AMTheme.heroGradient,
                                  startPoint: CGPoint(x: 0, y: 0),
                                  endPoint: CGPoint(x: 1, y: 1))
        hero.layer.cornerRadius = 28
        hero.layer.cornerCurve = .continuous
        hero.clipsToBounds = true
        hero.translatesAutoresizingMaskIntoConstraints = false

        let title = UILabel()
        title.text = "条码传图"
        title.font = AMTheme.displayFont(29)
        title.textColor = .white
        title.translatesAutoresizingMaskIntoConstraints = false

        let subtitle = UILabel()
        subtitle.text = "超广角扫码 · 4:3 按组拍照 · 直传 Mac"
        subtitle.font = .systemFont(ofSize: 14, weight: .medium)
        subtitle.textColor = UIColor.white.withAlphaComponent(0.82)
        subtitle.translatesAutoresizingMaskIntoConstraints = false

        let iconBackground = UIView()
        iconBackground.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        iconBackground.layer.cornerRadius = 34
        iconBackground.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: AMButton.image("barcode.viewfinder", pointSize: 32, weight: .semibold))
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        iconBackground.addSubview(icon)

        [title, subtitle, iconBackground].forEach { hero.addSubview($0) }

        NSLayoutConstraint.activate([
            hero.heightAnchor.constraint(equalToConstant: 144),

            title.leadingAnchor.constraint(equalTo: hero.leadingAnchor, constant: 20),
            title.bottomAnchor.constraint(equalTo: hero.centerYAnchor, constant: 1),

            subtitle.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5),
            subtitle.trailingAnchor.constraint(lessThanOrEqualTo: iconBackground.leadingAnchor, constant: -8),

            iconBackground.trailingAnchor.constraint(equalTo: hero.trailingAnchor, constant: -20),
            iconBackground.centerYAnchor.constraint(equalTo: hero.centerYAnchor),
            iconBackground.widthAnchor.constraint(equalToConstant: 68),
            iconBackground.heightAnchor.constraint(equalToConstant: 68),

            icon.centerXAnchor.constraint(equalTo: iconBackground.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconBackground.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 38),
            icon.heightAnchor.constraint(equalToConstant: 38)
        ])
        return hero
    }

    private func makeCard(title: String, rows: [UIView]) -> UIView {
        let card = UIView()
        card.backgroundColor = AMTheme.surface
        card.layer.cornerRadius = 24
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = AMTheme.separator.cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = AMTheme.sectionFont(20)
        titleLabel.textColor = AMTheme.textPrimary

        let stack = UIStackView(arrangedSubviews: [titleLabel] + rows)
        stack.axis = .vertical
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18)
        ])
        return card
    }

    private func makeInfoLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13, weight: .regular)
        label.textColor = AMTheme.textSecondary
        label.numberOfLines = 0
        return label
    }

    private func makeRow(title: String, control: UIView) -> UIView {
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.textColor = AMTheme.textPrimary
        label.numberOfLines = 0
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)

        control.translatesAutoresizingMaskIntoConstraints = false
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
        control.onTintColor = AMTheme.accent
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

    @objc private func compressChanged(_ control: UISwitch) {
        SettingsStore.shared.compressBeforeUpload = control.isOn
    }

    @objc private func captureGroupingChanged(_ control: UISwitch) {
        SettingsStore.shared.captureGroupingEnabled = control.isOn
        if !control.isOn {
            let submitted = CaptureGroupWorkflow.reconcileIfGroupingDisabled()
            if submitted > 0 {
                Toast.show("分组拍照已关闭，上一组 \(submitted) 张已提交上传", in: view)
            }
        }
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
            testResultLabel.textColor = AMTheme.danger
            return
        }

        testResultLabel.text = "正在测试…"
        testResultLabel.textColor = AMTheme.textSecondary
        testButton.isEnabled = false

        UploadService.shared.ping(baseURL: baseURL) { [weak self] result in
            guard let self else { return }
            self.testButton.isEnabled = true
            switch result {
            case .success:
                self.testResultLabel.text = "连接成功"
                self.testResultLabel.textColor = AMTheme.success
            case .failure(let error):
                self.testResultLabel.text = "连接失败：\(error.localizedDescription)"
                self.testResultLabel.textColor = AMTheme.danger
            }
        }
    }

    @objc private func openShortcuts() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }

    @objc private func openCamera() {
        tabBarController?.selectedIndex = 1
        if #available(iOS 16.0, *) {
            tabBarController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}
