import UIKit
import AVFoundation
import PhotosUI
import AudioToolbox

/// 拍照页：飓风相机风格的专业控制条，固定 4:3 取景，按组拍照、按组上传。
final class CameraViewController: UIViewController {

    // MARK: - 相机

    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let captureSession = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var videoInput: AVCaptureDeviceInput?
    private var captureDevice: AVCaptureDevice?
    private var rotationCoordinatorObject: AnyObject?
    private var lensOptions: [CameraLens.LensOption] = []
    private var currentLensIndex = 0
    private var isSessionConfigured = false
    private var isSessionStarted = false
    private var isCapturing = false
    private var focusResetWorkItem: DispatchWorkItem?
    private let landscapeControlGuide = UILayoutGuide()
    private var portraitLayoutConstraints: [NSLayoutConstraint] = []
    private var landscapeLayoutConstraints: [NSLayoutConstraint] = []
    private var appliedLandscapeLayout = false

    // MARK: - 拍照状态

    private enum FlashSetting {
        case auto
        case on
        case off

        var title: String {
            switch self {
            case .auto: return "自动"
            case .on: return "开启"
            case .off: return "关闭"
            }
        }

        var symbol: String {
            switch self {
            case .auto: return "bolt.badge.automatic.fill"
            case .on: return "bolt.fill"
            case .off: return "bolt.slash.fill"
            }
        }

        var captureMode: AVCaptureDevice.FlashMode {
            switch self {
            case .auto: return .auto
            case .on: return .on
            case .off: return .off
            }
        }

        var next: FlashSetting {
            switch self {
            case .auto: return .on
            case .on: return .off
            case .off: return .auto
            }
        }
    }

    private var flashSetting: FlashSetting = .auto

    // 手动选择相册照片/视频时，也加入当前正在拍摄的组。
    private var isImportingPhotos = false
    private var pendingResults: [PHPickerResult] = []
    private var importIndex = 0
    private var importAdded = 0
    private var importFailed = 0
    private var importSkipped = 0

    // MARK: - UI

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.text = "拍照"
        label.textColor = AMTheme.textPrimary
        label.font = AMTheme.displayFont(34)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let subtitleLabel: UILabel = {
        let label = UILabel()
        label.textColor = AMTheme.textSecondary
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.numberOfLines = 1
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.78
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let groupingLabel: UILabel = {
        let label = UILabel()
        label.text = "分组"
        label.textColor = AMTheme.textSecondary
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var groupingSwitch: UISwitch = {
        let control = UISwitch()
        control.onTintColor = AMTheme.accent
        control.transform = CGAffineTransform(scaleX: 0.84, y: 0.84)
        control.accessibilityLabel = "分组拍照"
        control.translatesAutoresizingMaskIntoConstraints = false
        control.addTarget(self, action: #selector(groupingSwitchChanged(_:)), for: .valueChanged)
        return control
    }()

    private let groupBadge: PaddedLabel = {
        let label = PaddedLabel()
        label.textColor = .white
        label.font = .systemFont(ofSize: 12, weight: .bold)
        label.textAlignment = .center
        label.backgroundColor = AMTheme.accent.withAlphaComponent(0.96)
        label.layer.cornerRadius = 15
        label.clipsToBounds = true
        label.insets = UIEdgeInsets(top: 7, left: 12, bottom: 7, right: 12)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let previewContainer: UIView = {
        let view = UIView()
        view.backgroundColor = .black
        view.layer.cornerRadius = 26
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let gridView = CameraGridView()
    private let focusRing = UIView()

    private let lensBadge: PaddedLabel = {
        let label = PaddedLabel()
        label.text = "1× 广角 · 4:3"
        label.textColor = .white
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.backgroundColor = UIColor.black.withAlphaComponent(0.46)
        label.layer.cornerRadius = 12
        label.clipsToBounds = true
        label.insets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let unavailableLabel: UILabel = {
        let label = UILabel()
        label.text = "相机不可用\n请确认设备有摄像头并已允许访问"
        label.textColor = .white
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.isHidden = true
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var albumButton: UIButton = {
        let button = AMButton.circle(symbol: "photo.on.rectangle.angled",
                                     diameter: 42,
                                     label: "从系统相册选择照片和视频")
        button.configuration?.baseBackgroundColor = UIColor.black.withAlphaComponent(0.46)
        button.configuration?.baseForegroundColor = .white
        button.configuration?.background.strokeColor = UIColor.white.withAlphaComponent(0.16)
        button.addTarget(self, action: #selector(pickFromLibrary), for: .touchUpInside)
        return button
    }()

    private let lensControl: UISegmentedControl = {
        let control = UISegmentedControl(items: [])
        control.selectedSegmentTintColor = AMTheme.accent
        control.backgroundColor = AMTheme.elevated
        control.setTitleTextAttributes([
            .foregroundColor: AMTheme.textPrimary,
            .font: UIFont.systemFont(ofSize: 13, weight: .semibold)
        ], for: .normal)
        control.setTitleTextAttributes([
            .foregroundColor: UIColor.white,
            .font: UIFont.systemFont(ofSize: 13, weight: .bold)
        ], for: .selected)
        control.layer.cornerRadius = 19
        control.layer.cornerCurve = .continuous
        control.clipsToBounds = true
        control.isEnabled = false
        control.translatesAutoresizingMaskIntoConstraints = false
        return control
    }()

    private lazy var flashButton: UIButton = {
        let button = AMButton.secondary(title: "闪光 自动", symbol: "bolt.badge.automatic.fill", height: 44)
        styleCompactButton(button)
        button.addTarget(self, action: #selector(toggleFlash), for: .touchUpInside)
        button.accessibilityLabel = "切换闪光灯模式"
        return button
    }()

    private lazy var startGroupButton: UIButton = {
        let button = AMButton.secondary(title: "开始新组", symbol: "folder.badge.plus", height: 44)
        styleCompactButton(button)
        button.addTarget(self, action: #selector(startNewGroup), for: .touchUpInside)
        button.accessibilityLabel = "上传当前组并开始新组"
        return button
    }()

    private let shutterRing: UIView = {
        let view = UIView()
        view.layer.cornerRadius = 49
        view.layer.borderWidth = 2
        view.layer.borderColor = UIColor.black.withAlphaComponent(0.18).cgColor
        view.isUserInteractionEnabled = false
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private lazy var shutterButton: UIButton = {
        let button = UIButton(type: .custom)
        button.backgroundColor = AMTheme.accent
        button.layer.cornerRadius = 42
        button.layer.borderWidth = 4
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.95).cgColor
        button.setImage(AMButton.image("camera.fill", pointSize: 26, weight: .bold), for: .normal)
        button.tintColor = .white
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(capturePhoto), for: .touchUpInside)
        button.accessibilityLabel = "拍照"
        return button
    }()

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AMTheme.background
        title = "拍照"
        setupUI()
        setupGestures()
        refreshControls()

        NotificationCenter.default.addObserver(self,
                                               selector: #selector(refreshControls),
                                               name: PhotoQueueStore.didChangeNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(refreshControls),
                                               name: CaptureGroupStore.didChangeNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(appDidBecomeActive),
                                               name: UIApplication.didBecomeActiveNotification,
                                               object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(groupingSettingChanged),
                                               name: SettingsStore.captureGroupingDidChangeNotification,
                                               object: nil)
        requestCameraAccessIfNeeded()
    }

    deinit {
        focusResetWorkItem?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        applyOrientationLayout(view.bounds.width > view.bounds.height)
        CaptureGroupWorkflow.reconcileIfGroupingDisabled()
        refreshControls()
        if isSessionConfigured {
            startSessionIfNeeded()
        } else {
            requestCameraAccessIfNeeded()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        tabBarController?.tabBar.isHidden = false
        stopSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let landscape = view.bounds.width > view.bounds.height
        if appliedLandscapeLayout != landscape {
            applyOrientationLayout(landscape)
        }
        previewLayer?.frame = previewContainer.bounds
        updateCaptureConnections()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        applyOrientationLayout(size.width > size.height)
        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.view.layoutIfNeeded()
        }, completion: { [weak self] _ in
            guard let self else { return }
            self.previewLayer?.frame = self.previewContainer.bounds
            self.updateCaptureConnections()
        })
    }

    override var prefersStatusBarHidden: Bool {
        appliedLandscapeLayout
    }

    /// 横屏时收起大标题和底部 Tab，把右侧做成相机控制列；竖屏恢复原来的布局。
    private func applyOrientationLayout(_ landscape: Bool) {
        titleLabel.isHidden = landscape
        subtitleLabel.isHidden = landscape
        if appliedLandscapeLayout != landscape {
            appliedLandscapeLayout = landscape
            if landscape {
                NSLayoutConstraint.deactivate(portraitLayoutConstraints)
                NSLayoutConstraint.activate(landscapeLayoutConstraints)
            } else {
                NSLayoutConstraint.deactivate(landscapeLayoutConstraints)
                NSLayoutConstraint.activate(portraitLayoutConstraints)
            }
            setNeedsStatusBarAppearanceUpdate()
        }
        tabBarController?.tabBar.isHidden = landscape
    }

    @objc private func appDidBecomeActive() {
        guard view.window != nil else { return }
        if isSessionConfigured {
            startSessionIfNeeded()
        } else {
            requestCameraAccessIfNeeded()
        }
    }

    // MARK: - UI

    private func setupUI() {
        [titleLabel, groupBadge, subtitleLabel, groupingLabel, groupingSwitch, previewContainer, lensControl,
         flashButton, startGroupButton, shutterRing, shutterButton].forEach {
            view.addSubview($0)
        }

        gridView.translatesAutoresizingMaskIntoConstraints = false
        gridView.isUserInteractionEnabled = false
        unavailableLabel.translatesAutoresizingMaskIntoConstraints = false

        focusRing.layer.borderColor = AMTheme.accentBright.cgColor
        focusRing.layer.borderWidth = 1.5
        focusRing.layer.cornerRadius = 10
        focusRing.isHidden = true
        focusRing.frame = CGRect(x: 0, y: 0, width: 66, height: 66)

        [gridView, lensBadge, albumButton, unavailableLabel].forEach {
            previewContainer.addSubview($0)
        }
        view.addLayoutGuide(landscapeControlGuide)

        let preferredWidth = previewContainer.widthAnchor.constraint(equalToConstant: 390)
        preferredWidth.priority = UILayoutPriority(750)
        let minimumWidth = previewContainer.widthAnchor.constraint(greaterThanOrEqualToConstant: 180)
        minimumWidth.priority = UILayoutPriority(500)

        let commonConstraints: [NSLayoutConstraint] = [
            gridView.topAnchor.constraint(equalTo: previewContainer.topAnchor),
            gridView.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor),
            gridView.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor),
            gridView.bottomAnchor.constraint(equalTo: previewContainer.bottomAnchor),

            lensBadge.leadingAnchor.constraint(equalTo: previewContainer.leadingAnchor, constant: 12),
            lensBadge.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 12),

            albumButton.topAnchor.constraint(equalTo: previewContainer.topAnchor, constant: 11),
            albumButton.trailingAnchor.constraint(equalTo: previewContainer.trailingAnchor, constant: -12),

            unavailableLabel.centerXAnchor.constraint(equalTo: previewContainer.centerXAnchor),
            unavailableLabel.centerYAnchor.constraint(equalTo: previewContainer.centerYAnchor),
            unavailableLabel.leadingAnchor.constraint(greaterThanOrEqualTo: previewContainer.leadingAnchor, constant: 24),
            unavailableLabel.trailingAnchor.constraint(lessThanOrEqualTo: previewContainer.trailingAnchor, constant: -24),

            lensControl.heightAnchor.constraint(equalToConstant: 38),
            shutterButton.widthAnchor.constraint(equalToConstant: 84),
            shutterButton.heightAnchor.constraint(equalToConstant: 84),
            shutterRing.centerXAnchor.constraint(equalTo: shutterButton.centerXAnchor),
            shutterRing.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
            shutterRing.widthAnchor.constraint(equalToConstant: 98),
            shutterRing.heightAnchor.constraint(equalToConstant: 98)
        ]

        portraitLayoutConstraints = [
            preferredWidth,
            minimumWidth,
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
            titleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),

            groupBadge.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            groupBadge.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            groupBadge.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor, constant: 8),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: groupingLabel.leadingAnchor, constant: -8),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),

            groupingSwitch.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            groupingSwitch.centerYAnchor.constraint(equalTo: subtitleLabel.centerYAnchor),
            groupingLabel.trailingAnchor.constraint(equalTo: groupingSwitch.leadingAnchor, constant: -2),
            groupingLabel.centerYAnchor.constraint(equalTo: subtitleLabel.centerYAnchor),

            previewContainer.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 10),
            previewContainer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            previewContainer.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -28),
            previewContainer.heightAnchor.constraint(equalTo: previewContainer.widthAnchor, multiplier: 4.0 / 3.0),
            previewContainer.bottomAnchor.constraint(lessThanOrEqualTo: lensControl.topAnchor, constant: -10),

            lensControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            lensControl.widthAnchor.constraint(equalTo: previewContainer.widthAnchor),
            lensControl.bottomAnchor.constraint(equalTo: shutterButton.topAnchor, constant: -18),

            shutterButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shutterButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),

            flashButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            flashButton.trailingAnchor.constraint(equalTo: shutterButton.leadingAnchor, constant: -12),
            flashButton.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
            flashButton.heightAnchor.constraint(equalToConstant: 44),

            startGroupButton.leadingAnchor.constraint(equalTo: shutterButton.trailingAnchor, constant: 12),
            startGroupButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            startGroupButton.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
            startGroupButton.heightAnchor.constraint(equalToConstant: 44)
        ]

        let landscapeHeightFill = previewContainer.heightAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.heightAnchor,
            constant: -16
        )
        landscapeHeightFill.priority = UILayoutPriority(750)

        landscapeLayoutConstraints = [
            landscapeHeightFill,

            previewContainer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            previewContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            previewContainer.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            previewContainer.widthAnchor.constraint(equalTo: previewContainer.heightAnchor, multiplier: 4.0 / 3.0),
            previewContainer.trailingAnchor.constraint(
                lessThanOrEqualTo: landscapeControlGuide.leadingAnchor,
                constant: -10
            ),

            landscapeControlGuide.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            landscapeControlGuide.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            landscapeControlGuide.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -4),
            landscapeControlGuide.widthAnchor.constraint(equalToConstant: 228),

            groupBadge.leadingAnchor.constraint(equalTo: landscapeControlGuide.leadingAnchor),
            groupBadge.topAnchor.constraint(equalTo: landscapeControlGuide.topAnchor),
            groupBadge.trailingAnchor.constraint(lessThanOrEqualTo: groupingLabel.leadingAnchor, constant: -8),
            groupingSwitch.trailingAnchor.constraint(equalTo: landscapeControlGuide.trailingAnchor),
            groupingSwitch.centerYAnchor.constraint(equalTo: groupBadge.centerYAnchor),
            groupingLabel.trailingAnchor.constraint(equalTo: groupingSwitch.leadingAnchor, constant: -2),
            groupingLabel.centerYAnchor.constraint(equalTo: groupBadge.centerYAnchor),

            flashButton.leadingAnchor.constraint(equalTo: landscapeControlGuide.leadingAnchor),
            flashButton.trailingAnchor.constraint(equalTo: landscapeControlGuide.trailingAnchor),
            flashButton.topAnchor.constraint(equalTo: groupBadge.bottomAnchor, constant: 14),
            flashButton.heightAnchor.constraint(equalToConstant: 44),

            startGroupButton.leadingAnchor.constraint(equalTo: landscapeControlGuide.leadingAnchor),
            startGroupButton.trailingAnchor.constraint(equalTo: landscapeControlGuide.trailingAnchor),
            startGroupButton.topAnchor.constraint(equalTo: flashButton.bottomAnchor, constant: 10),
            startGroupButton.heightAnchor.constraint(equalToConstant: 44),

            lensControl.leadingAnchor.constraint(equalTo: landscapeControlGuide.leadingAnchor),
            lensControl.trailingAnchor.constraint(equalTo: landscapeControlGuide.trailingAnchor),
            lensControl.bottomAnchor.constraint(equalTo: shutterButton.topAnchor, constant: -14),

            shutterButton.centerXAnchor.constraint(equalTo: landscapeControlGuide.centerXAnchor),
            shutterButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10)
        ]

        NSLayoutConstraint.activate(commonConstraints)
        NSLayoutConstraint.activate(portraitLayoutConstraints)

        lensControl.addTarget(self, action: #selector(lensChanged(_:)), for: .valueChanged)
    }

    private func styleCompactButton(_ button: UIButton) {
        guard var configuration = button.configuration else { return }
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        configuration.imagePadding = 4
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var attributes = $0
            attributes.font = UIFont.systemFont(ofSize: 14, weight: .bold)
            return attributes
        }
        button.configuration = configuration
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTapFocus(_:)))
        previewContainer.addGestureRecognizer(tap)
    }

    // MARK: - 权限与会话

    private func requestCameraAccessIfNeeded() {
        guard !isSessionConfigured else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSessionIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureSessionIfNeeded()
                        self.startSessionIfNeeded()
                    } else {
                        self.showPermissionAlert()
                    }
                }
            }
        default:
            showPermissionAlert()
        }
    }

    private func showPermissionAlert() {
        unavailableLabel.isHidden = false
        let alert = UIAlertController(title: "需要相机权限",
                                      message: "请在系统设置中允许本 App 使用摄像头",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "去设置", style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
    }

    private func configureSessionIfNeeded() {
        guard !isSessionConfigured else { return }

        let options = CameraLens.selectableOptions()
        guard !options.isEmpty else {
            unavailableLabel.isHidden = false
            refreshControls()
            return
        }

        let defaultIndex = CameraLens.defaultOptionIndex(in: options)
        let selectedOption = options[defaultIndex]
        guard let input = try? AVCaptureDeviceInput(device: selectedOption.device) else {
            unavailableLabel.isHidden = false
            refreshControls()
            return
        }

        captureSession.beginConfiguration()
        captureSession.sessionPreset = .photo
        guard captureSession.canAddInput(input), captureSession.canAddOutput(photoOutput) else {
            captureSession.commitConfiguration()
            unavailableLabel.isHidden = false
            refreshControls()
            return
        }
        captureSession.addInput(input)
        captureSession.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .quality
        captureSession.commitConfiguration()

        videoInput = input
        captureDevice = selectedOption.device
        lensOptions = options
        currentLensIndex = defaultIndex
        isSessionConfigured = true
        isSessionStarted = false
        unavailableLabel.isHidden = true
        configureCaptureDevice(for: selectedOption)

        let layer = AVCaptureVideoPreviewLayer(session: captureSession)
        layer.videoGravity = .resizeAspect
        layer.frame = previewContainer.bounds
        previewContainer.layer.insertSublayer(layer, at: 0)
        previewLayer = layer
        updateRotationCoordinator()

        lensControl.removeAllSegments()
        for (index, option) in options.enumerated() {
            lensControl.insertSegment(withTitle: option.selectorTitle, at: index, animated: false)
        }
        lensControl.selectedSegmentIndex = defaultIndex
        updateLensUI()
        updateCaptureConnections()
        updateFlashUI()
        refreshControls()
    }

    private func startSessionIfNeeded() {
        guard isSessionConfigured, !isSessionStarted else { return }
        isSessionStarted = true
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.captureSession.isRunning {
                self.captureSession.startRunning()
            }
        }
    }

    private func stopSession() {
        guard isSessionStarted else { return }
        isSessionStarted = false
        sessionQueue.async { [weak self] in
            guard let self, self.captureSession.isRunning else { return }
            self.captureSession.stopRunning()
        }
    }

    private func updateCaptureConnections() {
        guard let previewLayer else { return }
        let interfaceOrientation = view.window?.windowScene?.interfaceOrientation ?? .portrait

        if #available(iOS 17.0, *) {
            let angles = captureRotationAngles(for: interfaceOrientation)
            if let connection = previewLayer.connection,
               connection.isVideoRotationAngleSupported(angles.preview) {
                connection.videoRotationAngle = angles.preview
            }
            if let connection = photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(angles.capture) {
                connection.videoRotationAngle = angles.capture
            }
        } else {
            let videoOrientation = captureVideoOrientation(for: interfaceOrientation)
            if let connection = previewLayer.connection, connection.isVideoOrientationSupported {
                connection.videoOrientation = videoOrientation
            }
            if let connection = photoOutput.connection(with: .video),
               connection.isVideoOrientationSupported {
                connection.videoOrientation = videoOrientation
            }
        }
    }

    private func updateRotationCoordinator() {
        if #available(iOS 17.0, *) {
            guard let device = captureDevice, let previewLayer else {
                rotationCoordinatorObject = nil
                return
            }
            rotationCoordinatorObject = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        }
    }

    /// 横屏优先使用系统的 RotationCoordinator，自动兼容前后摄像头与不同设备方向。
    /// 竖屏始终返回 90°，避免旋转锁定开启时预览仍跟随重力转动。
    private func captureRotationAngles(for orientation: UIInterfaceOrientation) -> (preview: CGFloat, capture: CGFloat) {
        if #available(iOS 17.0, *), orientation.isLandscape,
           let rotationCoordinator = rotationCoordinatorObject as? AVCaptureDevice.RotationCoordinator {
            return (rotationCoordinator.videoRotationAngleForHorizonLevelPreview,
                    rotationCoordinator.videoRotationAngleForHorizonLevelCapture)
        }

        let front = captureDevice?.position == .front
        switch orientation {
        case .portrait:
            return (90, 90)
        case .portraitUpsideDown:
            return (270, 270)
        case .unknown:
            return (90, 90)
        case .landscapeLeft:
            return front ? (0, 0) : (180, 180)
        case .landscapeRight:
            return front ? (180, 180) : (0, 0)
        @unknown default:
            return (90, 90)
        }
    }

    private func captureVideoOrientation(for orientation: UIInterfaceOrientation) -> AVCaptureVideoOrientation {
        switch orientation {
        case .portrait:
            return .portrait
        case .portraitUpsideDown:
            return .portraitUpsideDown
        case .unknown:
            return .portrait
        case .landscapeLeft:
            return .landscapeRight
        case .landscapeRight:
            return .landscapeLeft
        @unknown default:
            return .portrait
        }
    }

    /// 每次切镜或重新进入相机后，恢复连续自动对焦/曝光，并开启虚拟多摄的自动微距切镜。
    @discardableResult
    private func configureCaptureDevice(for option: CameraLens.LensOption) -> Bool {
        let device = option.device
        focusResetWorkItem?.cancel()
        focusResetWorkItem = nil

        do {
            try device.lockForConfiguration()
            let center = CGPoint(x: 0.5, y: 0.5)
            let zoom = min(max(option.zoomFactor, device.minAvailableVideoZoomFactor),
                           device.maxAvailableVideoZoomFactor)
            device.videoZoomFactor = zoom

            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = center
            }
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = center
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            if device.isAutoFocusRangeRestrictionSupported {
                device.autoFocusRangeRestriction = .none
            }

            if device.activePrimaryConstituentDeviceSwitchingBehavior != .unsupported {
                device.setPrimaryConstituentDeviceSwitchingBehavior(
                    .auto,
                    restrictedSwitchingBehaviorConditions: []
                )
            }
            device.unlockForConfiguration()
            return true
        } catch {
            return false
        }
    }

    // MARK: - 镜头与闪光灯

    private func updateLensUI() {
        guard lensOptions.indices.contains(currentLensIndex) else { return }
        let option = lensOptions[currentLensIndex]
        lensBadge.text = "\(option.title) · 4:3"
    }

    private var flashAvailable: Bool {
        guard let device = captureDevice, device.position == .back, device.hasFlash else { return false }
        guard device.isFlashAvailable else { return false }
        let modes = photoOutput.supportedFlashModes
        return modes.contains(.on) || modes.contains(.auto)
    }

    private func updateFlashUI() {
        guard var configuration = flashButton.configuration else { return }
        if !flashAvailable {
            configuration.title = "闪光 不可用"
            configuration.image = AMButton.image("bolt.slash.fill", pointSize: 15)
            configuration.baseForegroundColor = AMTheme.textTertiary
            configuration.baseBackgroundColor = AMTheme.elevated
        } else {
            configuration.title = "闪光 \(flashSetting.title)"
            configuration.image = AMButton.image(flashSetting.symbol, pointSize: 15) ?? AMButton.image("bolt.fill", pointSize: 15)
            configuration.baseForegroundColor = flashSetting == .off ? AMTheme.textSecondary : AMTheme.accent
            configuration.baseBackgroundColor = flashSetting == .on
                ? AMTheme.accent.withAlphaComponent(0.14)
                : AMTheme.elevated
        }
        flashButton.configuration = configuration
    }

    @objc private func toggleFlash() {
        guard flashAvailable else { return }
        flashSetting = flashSetting.next
        updateFlashUI()
    }

    @objc private func lensChanged(_ control: UISegmentedControl) {
        let targetIndex = control.selectedSegmentIndex
        guard targetIndex != currentLensIndex,
              lensOptions.indices.contains(targetIndex),
              let oldInput = videoInput else {
            control.selectedSegmentIndex = currentLensIndex
            return
        }
        let targetOption = lensOptions[targetIndex]

        // 虚拟多摄的多个焦段共用同一个 input，只调整 zoom factor 即可快速切换。
        if let currentDevice = captureDevice,
           currentDevice.uniqueID == targetOption.device.uniqueID {
            guard configureCaptureDevice(for: targetOption) else {
                control.selectedSegmentIndex = currentLensIndex
                Toast.show("此镜头暂时不可用", in: view)
                return
            }
            currentLensIndex = targetIndex
            updateLensUI()
            updateFlashUI()
            refreshControls()
            UISelectionFeedbackGenerator().selectionChanged()
            return
        }

        let newInput: AVCaptureDeviceInput
        do {
            newInput = try AVCaptureDeviceInput(device: targetOption.device)
        } catch {
            control.selectedSegmentIndex = currentLensIndex
            Toast.show("此镜头暂时不可用", in: view)
            return
        }

        var didSwitch = false
        sessionQueue.sync {
            captureSession.beginConfiguration()
            captureSession.removeInput(oldInput)
            if captureSession.canAddInput(newInput) {
                captureSession.addInput(newInput)
                didSwitch = true
            } else {
                captureSession.addInput(oldInput)
            }
            captureSession.commitConfiguration()
        }

        if didSwitch {
            videoInput = newInput
            captureDevice = targetOption.device
            updateRotationCoordinator()
            currentLensIndex = targetIndex
            configureCaptureDevice(for: targetOption)
            updateLensUI()
            updateCaptureConnections()
            updateFlashUI()
            refreshControls()
            UISelectionFeedbackGenerator().selectionChanged()
        } else {
            control.selectedSegmentIndex = currentLensIndex
            Toast.show("此镜头暂时不可用", in: view)
        }
    }

    // MARK: - 控制状态

    @objc private func refreshControls() {
        let groupingEnabled = SettingsStore.shared.captureGroupingEnabled
        groupingSwitch.isOn = groupingEnabled

        var currentGroupCount = 0
        if groupingEnabled {
            let group = CaptureGroupStore.shared.currentGroup
            currentGroupCount = PhotoQueueStore.shared.all().filter {
                $0.groupFolder == group.folderName && $0.status == .collecting
            }.count
            groupBadge.text = "\(group.displayName) · \(currentGroupCount) 张"
            groupBadge.textColor = .white
            groupBadge.backgroundColor = AMTheme.accent.withAlphaComponent(0.96)
            subtitleLabel.text = currentGroupCount > 0
                ? "本组 \(currentGroupCount) 张 · 点「开始新组」上传本组"
                : "4:3 画幅 · 按组拍摄，按组上传"
        } else {
            groupBadge.text = "不分组"
            groupBadge.textColor = AMTheme.textSecondary
            groupBadge.backgroundColor = AMTheme.elevated
            subtitleLabel.text = "4:3 画幅 · 单张拍完自动上传"
        }
        startGroupButton.isHidden = !groupingEnabled

        let idle = isSessionConfigured && !isCapturing && !isImportingPhotos
        groupingSwitch.isEnabled = !isCapturing && !isImportingPhotos
        shutterButton.isEnabled = idle
        shutterButton.alpha = idle ? 1 : 0.55
        lensControl.isEnabled = idle && lensOptions.count > 1
        lensControl.alpha = idle ? 1 : 0.6
        let canFlash = flashAvailable && idle
        flashButton.isEnabled = canFlash
        flashButton.alpha = canFlash ? 1 : 0.45
        let canStartGroup = groupingEnabled && currentGroupCount > 0 && idle
        startGroupButton.isEnabled = canStartGroup
        startGroupButton.alpha = canStartGroup ? 1 : 0.45
        albumButton.isEnabled = idle
        albumButton.alpha = idle ? 1 : 0.5
        updateFlashUI()
    }

    @objc private func groupingSettingChanged() {
        refreshControls()
    }

    @objc private func groupingSwitchChanged(_ control: UISwitch) {
        SettingsStore.shared.captureGroupingEnabled = control.isOn
        if !control.isOn {
            let submitted = CaptureGroupWorkflow.reconcileIfGroupingDisabled()
            if submitted > 0 {
                Toast.show("分组拍照已关闭，上一组 \(submitted) 张已提交上传", in: view)
            }
        }
        refreshControls()
    }

    // MARK: - 对焦

    @objc private func handleTapFocus(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: previewContainer)
        focus(at: point)
    }

    private func focus(at point: CGPoint) {
        guard let device = captureDevice, device.isFocusPointOfInterestSupported else { return }
        showFocusRing(at: point)

        let devicePoint = previewLayer?.captureDevicePointConverted(fromLayerPoint: point)
            ?? CGPoint(x: 0.5, y: 0.5)
        let targetDeviceID = device.uniqueID
        focusResetWorkItem?.cancel()
        do {
            try device.lockForConfiguration()
            device.focusPointOfInterest = devicePoint
            if device.isFocusModeSupported(.autoFocus) {
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
                device.exposurePointOfInterest = devicePoint
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch {
            // 对焦失败不影响拍摄
            return
        }

        // 单次对焦完成后切回连续自动对焦，避免相机一直锁在刚才的焦点。
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.captureDevice?.uniqueID == targetDeviceID else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
            } catch {
                // 恢复持续对焦失败时保留当前对焦结果。
            }
            self.focusResetWorkItem = nil
        }
        focusResetWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func showFocusRing(at point: CGPoint) {
        focusRing.removeFromSuperview()
        focusRing.center = point
        focusRing.transform = CGAffineTransform(scaleX: 1.4, y: 1.4)
        focusRing.alpha = 1
        focusRing.isHidden = false
        previewContainer.addSubview(focusRing)

        UIView.animate(withDuration: 0.22, animations: {
            self.focusRing.transform = .identity
        }, completion: { _ in
            UIView.animate(withDuration: 0.25, delay: 0.5, animations: {
                self.focusRing.alpha = 0
            }, completion: { _ in
                self.focusRing.isHidden = true
            })
        })
    }

    // MARK: - 拍照

    @objc private func capturePhoto() {
        guard isSessionConfigured, !isCapturing, !isImportingPhotos else { return }

        if let available = FileStorage.availableDiskSpace(), available < 50 * 1024 * 1024 {
            Toast.show("可用存储空间不足，请先清理", in: view)
            return
        }

        isCapturing = true
        refreshControls()
        animateShutter()

        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.photoQualityPrioritization = .quality
        if flashAvailable, photoOutput.supportedFlashModes.contains(flashSetting.captureMode) {
            settings.flashMode = flashSetting.captureMode
        }
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    private func animateShutter() {
        AudioServicesPlaySystemSound(1108)
        UIView.animate(withDuration: 0.08, animations: {
            self.shutterButton.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
        }, completion: { _ in
            UIView.animate(withDuration: 0.12) {
                self.shutterButton.transform = .identity
            }
        })
    }

    private func finishCapture(image: UIImage?,
                               originalJPEGData: Data? = nil,
                               message: String?) {
        isCapturing = false
        if let image {
            let normalized = ImageCompressor.cropToFourThree(image)
            // 正常 4:3 拍摄直接保存相机回传的原始 JPEG 字节，不缩放、不重新编码。
            let originalData = normalized === image ? originalJPEGData : nil
            if persist(image: normalized, originalJPEGData: originalData) {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        } else if let message {
            Toast.show(message, in: view)
        }
        refreshControls()
    }

    /// 分组开启时生成组内 collecting 任务；关闭时直接生成普通 waiting 任务并上传。
    @discardableResult
    private func persist(image: UIImage, originalJPEGData: Data? = nil) -> Bool {
        let groupingEnabled = SettingsStore.shared.captureGroupingEnabled
        let groupFolder: String? = groupingEnabled
            ? CaptureGroupStore.shared.currentGroup.folderName
            : nil
        let data: Data
        if let originalJPEGData {
            data = originalJPEGData
        } else {
            // 只有需要中心裁剪成 4:3 的异常画幅才会走到这里；不缩放并使用最高 JPEG 质量。
            guard let encoded = ImageCompressor.encodeJPEG(image, compress: false) else {
                Toast.show("照片编码失败", in: view)
                return false
            }
            data = encoded
        }

        let fileName = FileStorage.nextCameraPhotoFileName()
        let relativePath: String
        do {
            relativePath = try FileStorage.saveJPEG(data, fileName: fileName)
        } catch {
            Toast.show("照片保存失败", in: view)
            return false
        }

        let actualName = (relativePath as NSString).lastPathComponent
        let thumbnailPath = FileStorage.saveThumbnail(from: image, fileName: actualName)
        let fileURL = FileStorage.absoluteURL(for: relativePath)
        let now = Date()

        let task = PhotoTask(id: UUID().uuidString,
                             fileName: actualName,
                             localPath: relativePath,
                             thumbnailPath: thumbnailPath,
                             fileSize: data.count,
                             createTime: now,
                             captureTime: now,
                             source: .app,
                             status: groupingEnabled ? .collecting : .waiting,
                             retryCount: 0,
                             sha256: UploadService.sha256(of: fileURL) ?? "",
                             uploadedTime: nil,
                             localDeleted: false,
                             errorMessage: nil,
                             mediaType: .photo,
                             assetIdentifier: nil,
                             groupFolder: groupFolder)

        guard PhotoQueueStore.shared.add(task) else {
            FileStorage.delete(relativePath: relativePath)
            FileStorage.delete(relativePath: thumbnailPath)
            Toast.show("待传队列已满（\(Constants.queueLimit) 条），请先清理", in: view)
            return false
        }

        if !groupingEnabled {
            TransferManager.shared.upload(id: task.id)
        }
        refreshControls()
        return true
    }

    @objc private func startNewGroup() {
        guard SettingsStore.shared.captureGroupingEnabled else { return }
        guard !isCapturing, !isImportingPhotos else { return }
        let groupStore = CaptureGroupStore.shared
        let previous = groupStore.currentGroup
        let groupTasks = PhotoQueueStore.shared.all().filter {
            $0.groupFolder == previous.folderName && $0.status == .collecting
        }
        guard !groupTasks.isEmpty else {
            Toast.show("先拍几张照片，再开始新组", in: view)
            return
        }

        let ids = groupTasks.sorted { $0.createTime < $1.createTime }.map { $0.id }
        groupStore.startNewGroup()
        refreshControls()
        TransferManager.shared.uploadGroup(ids: ids)
        let nextGroup = groupStore.currentGroup
        Toast.show("\(previous.displayName)已提交上传，已开始\(nextGroup.displayName)", in: view)
    }

    // MARK: - 从相册选择照片/视频，加入当前组

    @objc private func pickFromLibrary() {
        guard !isImportingPhotos, !isCapturing else { return }
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .any(of: [.images, .videos])
        configuration.selectionLimit = 0
        configuration.preferredAssetRepresentationMode = .current

        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }

    private func beginImport(_ results: [PHPickerResult]) {
        guard !results.isEmpty, !isImportingPhotos else { return }
        pendingResults = results
        importIndex = 0
        importAdded = 0
        importFailed = 0
        importSkipped = 0
        isImportingPhotos = true
        refreshControls()
        importNextResult()
    }

    private func importNextResult() {
        guard importIndex < pendingResults.count else {
            finishImport()
            return
        }

        let pickerResult = pendingResults[importIndex]
        importIndex += 1
        let groupingEnabled = SettingsStore.shared.captureGroupingEnabled
        let groupFolder: String? = groupingEnabled
            ? CaptureGroupStore.shared.currentGroup.folderName
            : nil

        PhotoLibraryImporter.makeTask(from: pickerResult, groupFolder: groupFolder) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let task):
                    if PhotoQueueStore.shared.add(task) {
                        self.importAdded += 1
                        if !groupingEnabled {
                            TransferManager.shared.upload(id: task.id)
                        }
                    } else {
                        FileStorage.delete(relativePath: task.localPath)
                        FileStorage.delete(relativePath: task.thumbnailPath)
                        self.importFailed += 1
                        self.importSkipped += self.pendingResults.count - self.importIndex
                        self.finishImport()
                        return
                    }
                case .failure:
                    self.importFailed += 1
                }
                self.importNextResult()
            }
        }
    }

    private func finishImport() {
        let added = importAdded
        let failed = importFailed
        let skipped = importSkipped
        pendingResults = []
        importIndex = 0
        isImportingPhotos = false
        refreshControls()

        if added > 0 {
            let groupingEnabled = SettingsStore.shared.captureGroupingEnabled
            var message = groupingEnabled
                ? "已加入\(CaptureGroupStore.shared.currentGroup.displayName) \(added) 项"
                : "已添加 \(added) 项，自动逐张上传"
            if failed > 0 { message += "，失败 \(failed) 项" }
            if skipped > 0 { message += "，队列已满跳过 \(skipped) 项" }
            Toast.show(message, in: view)
        } else if skipped > 0 {
            Toast.show("待传队列已满，请先清理后再选择", in: view)
        } else if failed > 0 {
            Toast.show("没有可导入的内容，请重试", in: view)
        }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension CameraViewController: AVCapturePhotoCaptureDelegate {

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else {
            DispatchQueue.main.async { [weak self] in
                self?.finishCapture(image: nil, message: "拍照失败，请重试")
            }
            return
        }
        DispatchQueue.main.async { [weak self] in
            self?.finishCapture(image: image, originalJPEGData: data, message: nil)
        }
    }
}

// MARK: - PHPickerViewControllerDelegate

extension CameraViewController: PHPickerViewControllerDelegate {

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            self?.beginImport(results)
        }
    }
}

// MARK: - Rule-of-thirds grid

private final class CameraGridView: UIView {

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setStrokeColor(UIColor.white.withAlphaComponent(0.28).cgColor)
        context.setLineWidth(0.7)

        for fraction in [CGFloat(1.0 / 3.0), CGFloat(2.0 / 3.0)] {
            let x = rect.width * fraction
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: rect.height))
            let y = rect.height * fraction
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: rect.width, y: y))
        }
        context.strokePath()
    }
}
