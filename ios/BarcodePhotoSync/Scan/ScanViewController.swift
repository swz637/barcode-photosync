import UIKit
import AVFoundation
import Vision
import PhotosUI

/// 条码扫描页：固定使用后置超广角，Apple Music 风格浮层。
final class ScanViewController: UIViewController {

    // MARK: - 相机

    private let captureSession = AVCaptureSession()
    private let metadataOutput = AVCaptureMetadataOutput()
    private var previewLayer: AVCaptureVideoPreviewLayer!
    private var captureDevice: AVCaptureDevice?
    private let sessionQueue = DispatchQueue(label: "scan.session")

    // MARK: - 状态

    private var isCaptured = false
    private var isTorchOn = false
    private var isSessionConfigured = false
    private var lastROIBounds = CGRect.zero
    private var lastAppliedROI = CGRect.zero

    // MARK: - UI

    private let topFade: AMGradientView = {
        let view = AMGradientView(
            colors: [UIColor.white.withAlphaComponent(0.96), UIColor.white.withAlphaComponent(0)],
            startPoint: CGPoint(x: 0.5, y: 0),
            endPoint: CGPoint(x: 0.5, y: 1)
        )
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let bottomFade: AMGradientView = {
        let view = AMGradientView(
            colors: [UIColor.white.withAlphaComponent(0), UIColor.white.withAlphaComponent(0.97)],
            startPoint: CGPoint(x: 0.5, y: 0),
            endPoint: CGPoint(x: 0.5, y: 1)
        )
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.text = "扫描"
        label.textColor = AMTheme.textPrimary
        label.font = AMTheme.displayFont(34)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let subtitleLabel: UILabel = {
        let label = UILabel()
        label.text = "超广角实时识别 · 对准条码自动捕获"
        label.textColor = AMTheme.textSecondary
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.numberOfLines = 1
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let lensBadgeLabel: PaddedLabel = {
        let label = PaddedLabel()
        label.text = "超广角 0.5×"
        label.textColor = .white
        label.font = .systemFont(ofSize: 12, weight: .bold)
        label.backgroundColor = AMTheme.accent.withAlphaComponent(0.94)
        label.layer.cornerRadius = 15
        label.clipsToBounds = true
        label.insets = UIEdgeInsets(top: 7, left: 12, bottom: 7, right: 12)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let resultLabel: PaddedLabel = {
        let label = PaddedLabel()
        label.text = "将条形码放入框内"
        label.textColor = AMTheme.textPrimary
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textAlignment = .center
        label.backgroundColor = AMTheme.surface.withAlphaComponent(0.88)
        label.layer.cornerRadius = 18
        label.layer.borderWidth = 1
        label.layer.borderColor = AMTheme.separator.cgColor
        label.clipsToBounds = true
        label.numberOfLines = 3
        label.lineBreakMode = .byTruncatingMiddle
        label.insets = UIEdgeInsets(top: 14, left: 18, bottom: 14, right: 18)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let scanFrameView: AMGradientBorderView = {
        let view = AMGradientBorderView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let scanLine: AMGradientView = {
        let view = AMGradientView(
            colors: [AMTheme.accentBright.withAlphaComponent(0), AMTheme.accentBright,
                     .white, AMTheme.accentBright, AMTheme.accentBright.withAlphaComponent(0)],
            startPoint: CGPoint(x: 0, y: 0.5),
            endPoint: CGPoint(x: 1, y: 0.5)
        )
        view.alpha = 0.95
        view.layer.shadowColor = AMTheme.accent.cgColor
        view.layer.shadowOpacity = 0.9
        view.layer.shadowRadius = 6
        view.layer.shadowOffset = .zero
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private lazy var rescanButton: UIButton = {
        let button = AMButton.primary(title: "继续扫描", symbol: "arrow.clockwise", height: 52)
        button.isHidden = true
        button.addTarget(self, action: #selector(rescanTapped), for: .touchUpInside)
        return button
    }()

    private lazy var torchButton: UIButton = {
        let button = AMButton.circle(symbol: "flashlight.off.fill", diameter: 52, label: "手电筒")
        button.addTarget(self, action: #selector(toggleTorch), for: .touchUpInside)
        return button
    }()

    private lazy var albumButton: UIButton = {
        let button = AMButton.circle(symbol: "photo.on.rectangle.angled",
                                     diameter: 52,
                                     label: "从相册识别")
        button.addTarget(self, action: #selector(openAlbum), for: .touchUpInside)
        return button
    }()

    private lazy var historyButton: UIButton = {
        let button = AMButton.circle(symbol: "clock.arrow.circlepath",
                                     diameter: 52,
                                     label: "扫码历史")
        button.addTarget(self, action: #selector(showHistory), for: .touchUpInside)
        return button
    }()

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AMTheme.background
        title = "扫描"
        setupUI()
        requestCameraAccessIfNeeded()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        applyCapturedAppearance()
        if !isCaptured {
            startSessionIfNeeded()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        view.layoutIfNeeded()
        if !isCaptured {
            startScanLineAnimation()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSession()
        stopScanLineAnimation()
        if isTorchOn { setTorch(false) }
    }

    // MARK: - UI

    private func setupUI() {
        previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previewLayer)

        [topFade, bottomFade, titleLabel, subtitleLabel, lensBadgeLabel,
         resultLabel, scanFrameView, torchButton, albumButton, historyButton, rescanButton].forEach {
            view.addSubview($0)
        }
        scanFrameView.addSubview(scanLine)

        NSLayoutConstraint.activate([
            topFade.topAnchor.constraint(equalTo: view.topAnchor),
            topFade.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topFade.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topFade.heightAnchor.constraint(equalToConstant: 250),

            bottomFade.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomFade.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bottomFade.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bottomFade.heightAnchor.constraint(equalToConstant: 250),

            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
            titleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),

            lensBadgeLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            lensBadgeLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20),

            resultLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            resultLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            resultLabel.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 18),

            scanFrameView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scanFrameView.topAnchor.constraint(equalTo: resultLabel.bottomAnchor, constant: 24),
            scanFrameView.widthAnchor.constraint(equalToConstant: Constants.scanFrameWidth),
            scanFrameView.heightAnchor.constraint(equalToConstant: Constants.scanFrameHeight),

            scanLine.leadingAnchor.constraint(equalTo: scanFrameView.leadingAnchor, constant: 20),
            scanLine.trailingAnchor.constraint(equalTo: scanFrameView.trailingAnchor, constant: -20),
            scanLine.topAnchor.constraint(equalTo: scanFrameView.topAnchor, constant: 16),
            scanLine.heightAnchor.constraint(equalToConstant: 2),

            torchButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            torchButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),

            albumButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            albumButton.centerYAnchor.constraint(equalTo: torchButton.centerYAnchor),

            historyButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),
            historyButton.centerYAnchor.constraint(equalTo: torchButton.centerYAnchor),

            rescanButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            rescanButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            rescanButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 210)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer.frame = view.bounds
        updateRectOfInterest()
    }

    // MARK: - 扫描动效

    private func startScanLineAnimation() {
        guard !isCaptured, scanFrameView.bounds.height > 32 else { return }
        scanLine.layer.removeAllAnimations()
        scanLine.transform = .identity
        scanLine.isHidden = false
        view.layoutIfNeeded()
        let travel = max(scanFrameView.bounds.height - 34, 16)
        UIView.animate(withDuration: 1.8,
                       delay: 0,
                       options: [.repeat, .autoreverse, .curveEaseInOut, .allowUserInteraction]) {
            self.scanLine.transform = CGAffineTransform(translationX: 0, y: travel)
        }
    }

    private func stopScanLineAnimation() {
        scanLine.layer.removeAllAnimations()
        scanLine.transform = .identity
        scanLine.isHidden = true
    }

    private func applyCapturedAppearance() {
        resultLabel.backgroundColor = isCaptured
            ? AMTheme.accent.withAlphaComponent(0.96)
            : AMTheme.surface.withAlphaComponent(0.88)
        resultLabel.textColor = isCaptured ? .white : AMTheme.textPrimary
        resultLabel.layer.borderColor = isCaptured
            ? UIColor.clear.cgColor
            : AMTheme.separator.cgColor
        scanFrameView.isHidden = isCaptured
        scanLine.isHidden = isCaptured
        rescanButton.isHidden = !isCaptured
        [torchButton, albumButton, historyButton].forEach { $0.isHidden = isCaptured }
    }

    // MARK: - 权限

    private func requestCameraAccessIfNeeded() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSessionIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureSessionIfNeeded()
                        if !self.isCaptured { self.startSessionIfNeeded() }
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

    // MARK: - 相机配置

    private func configureSessionIfNeeded() {
        guard !isSessionConfigured else { return }
        // 相机设备的创建与会话配置较耗时，放到后台串行队列，避免首帧卡顿主线程。
        sessionQueue.async { [weak self] in
            self?.performSessionConfiguration()
        }
    }

    /// 只在 sessionQueue 上执行，切勿在主线程直接调用。
    private func performSessionConfiguration() {
        guard !isSessionConfigured else { return }
        // 始终优先选用后置超广角；仅无超广角硬件的旧设备回退到广角。
        guard let device = CameraLens.preferredBackDevice(),
              let input = try? AVCaptureDeviceInput(device: device) else {
            DispatchQueue.main.async { [weak self] in
                self?.resultLabel.text = "当前设备不支持相机"
            }
            return
        }

        let session = captureSession
        session.beginConfiguration()
        session.sessionPreset = .high
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            DispatchQueue.main.async { [weak self] in
                self?.resultLabel.text = "无法启用相机"
            }
            return
        }
        session.addInput(input)

        guard session.canAddOutput(metadataOutput) else {
            session.commitConfiguration()
            DispatchQueue.main.async { [weak self] in
                self?.resultLabel.text = "无法启用扫码识别"
            }
            return
        }
        session.addOutput(metadataOutput)
        metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
        metadataOutput.metadataObjectTypes = Constants.supportedMetadataTypes
        session.commitConfiguration()

        captureDevice = device
        isSessionConfigured = true

        let ultraWide = CameraLens.isUltraWide(device)
        let title = CameraLens.lensTitle(for: device)
        let hasTorch = device.hasTorch

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lensBadgeLabel.text = title
            self.subtitleLabel.text = ultraWide
                ? "超广角实时识别 · 对准条码自动捕获"
                : "广角实时识别 · 当前设备没有超广角"
            self.torchButton.isEnabled = hasTorch
            self.torchButton.alpha = hasTorch ? 1 : 0.35
            self.updateRectOfInterest()
            // 配置完成后若页面可见且未捕获，立即启动。
            if self.view.window != nil, !self.isCaptured {
                self.startSessionIfNeeded()
            }
        }
    }

    /// 只有扫描框内才识别。
    private func updateRectOfInterest() {
        guard isSessionConfigured, scanFrameView.bounds.width > 0 else { return }
        guard scanFrameView.frame != lastROIBounds else { return }
        let rect = previewLayer.metadataOutputRectConverted(fromLayerRect: scanFrameView.frame)
        guard rect.width > 0, rect.height > 0, rect.maxX <= 1.01, rect.maxY <= 1.01 else { return }
        guard rect != lastAppliedROI else { return }
        metadataOutput.rectOfInterest = rect
        lastROIBounds = scanFrameView.frame
        lastAppliedROI = rect
    }

    private func startSessionIfNeeded() {
        guard isSessionConfigured else { return }
        sessionQueue.async { [weak self] in
            guard let self, !self.captureSession.isRunning else { return }
            self.captureSession.startRunning()
        }
    }

    private func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self, self.captureSession.isRunning else { return }
            self.captureSession.stopRunning()
        }
    }

    // MARK: - 扫码结果

    private func handleScanned(code: String) {
        guard !isCaptured else { return }
        isCaptured = true

        UINotificationFeedbackGenerator().notificationOccurred(.success)
        stopSession()
        stopScanLineAnimation()

        if SettingsStore.shared.autoCopyBarcode {
            UIPasteboard.general.string = code
            resultLabel.text = "已复制：\(code)"
            Toast.show("已自动复制到剪贴板", in: view)
        } else {
            resultLabel.text = "扫描结果：\(code)"
        }

        ScanHistoryStore.shared.add(code)
        applyCapturedAppearance()
    }

    @objc private func rescanTapped() {
        isCaptured = false
        resultLabel.text = "将条形码放入框内"
        applyCapturedAppearance()
        startSessionIfNeeded()
        startScanLineAnimation()
    }

    // MARK: - 手电筒

    @objc private func toggleTorch() {
        setTorch(!isTorchOn)
    }

    private func setTorch(_ on: Bool) {
        guard let device = captureDevice, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
            isTorchOn = on

            var configuration = torchButton.configuration
            configuration?.image = AMButton.image(
                on ? "flashlight.on.fill" : "flashlight.off.fill",
                pointSize: 18
            )
            configuration?.baseForegroundColor = on ? AMTheme.warning : AMTheme.textPrimary
            torchButton.configuration = configuration
        } catch {
            Toast.show("手电筒不可用", in: view)
        }
    }

    // MARK: - 相册识别

    @objc private func openAlbum() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }

    private func detectBarcode(in image: UIImage) {
        guard let cgImage = image.cgImage else {
            Toast.show("图片无法解析", in: view)
            return
        }

        let request = VNDetectBarcodesRequest { [weak self] request, _ in
            guard let self else { return }
            let results = (request.results as? [VNBarcodeObservation]) ?? []
            let code = results.compactMap { $0.payloadStringValue }.first
            DispatchQueue.main.async {
                if let code {
                    self.isCaptured = false
                    self.handleScanned(code: code)
                } else {
                    Toast.show("未识别到条形码", in: self.view)
                }
            }
        }
        request.symbologies = Constants.supportedLevelSymbologies

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        DispatchQueue.global(qos: .userInitiated).async {
            try? handler.perform([request])
        }
    }

    // MARK: - 历史

    @objc private func showHistory() {
        let controller = ScanHistoryViewController()
        let nav = UINavigationController(rootViewController: controller)
        nav.navigationBar.prefersLargeTitles = true
        nav.modalPresentationStyle = .pageSheet
        present(nav, animated: true)
    }
}

// MARK: - AVCaptureMetadataOutputObjectsDelegate

extension ScanViewController: AVCaptureMetadataOutputObjectsDelegate {

    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let code = object.stringValue,
              !code.isEmpty else { return }
        handleScanned(code: code)
    }
}

// MARK: - PHPickerViewControllerDelegate

extension ScanViewController: PHPickerViewControllerDelegate {

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider,
              provider.canLoadObject(ofClass: UIImage.self) else { return }

        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let image = object as? UIImage else { return }
            DispatchQueue.main.async {
                self?.detectBarcode(in: image)
            }
        }
    }
}
