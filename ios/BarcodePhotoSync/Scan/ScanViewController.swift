import UIKit
import AVFoundation
import Vision
import PhotosUI

/// 条码扫描页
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

    // MARK: - UI

    private let scanFrameView: UIView = {
        let view = UIView()
        view.layer.borderColor = UIColor.systemGreen.cgColor
        view.layer.borderWidth = Constants.scanFrameBorderWidth
        view.layer.cornerRadius = Constants.scanFrameCornerRadius
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let resultLabel: PaddedLabel = {
        let label = PaddedLabel()
        label.text = "将条形码放入框内"
        label.textColor = .white
        label.font = .systemFont(ofSize: 16, weight: .medium)
        label.textAlignment = .center
        label.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.numberOfLines = 2
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private lazy var rescanButton: UIButton = {
        let button = UIButton(type: .system)
        button.setTitle("重新扫描", for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.backgroundColor = .systemGreen
        button.layer.cornerRadius = 22
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.isHidden = true
        button.addTarget(self, action: #selector(rescanTapped), for: .touchUpInside)
        return button
    }()

    private lazy var torchButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "flashlight.off.fill"), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        button.layer.cornerRadius = 25
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(toggleTorch), for: .touchUpInside)
        return button
    }()

    private lazy var albumButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "photo.on.rectangle"), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        button.layer.cornerRadius = 25
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(openAlbum), for: .touchUpInside)
        return button
    }()

    private lazy var historyButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "clock.arrow.circlepath"), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        button.layer.cornerRadius = 22
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(showHistory), for: .touchUpInside)
        return button
    }()

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        title = "扫码"
        setupUI()
        requestCameraAccessIfNeeded()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        startSessionIfNeeded()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSession()
        if isTorchOn { setTorch(false) }
    }

    // MARK: - UI

    private func setupUI() {
        previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previewLayer)

        [scanFrameView, resultLabel, rescanButton, torchButton, albumButton, historyButton].forEach {
            view.addSubview($0)
        }

        NSLayoutConstraint.activate([
            scanFrameView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            scanFrameView.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -40),
            scanFrameView.widthAnchor.constraint(equalToConstant: Constants.scanFrameWidth),
            scanFrameView.heightAnchor.constraint(equalToConstant: Constants.scanFrameHeight),

            resultLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            resultLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            resultLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),

            rescanButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            rescanButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -32),
            rescanButton.widthAnchor.constraint(equalToConstant: 160),
            rescanButton.heightAnchor.constraint(equalToConstant: 44),

            torchButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 30),
            torchButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -32),
            torchButton.widthAnchor.constraint(equalToConstant: 50),
            torchButton.heightAnchor.constraint(equalToConstant: 50),

            albumButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -30),
            albumButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -32),
            albumButton.widthAnchor.constraint(equalToConstant: 50),
            albumButton.heightAnchor.constraint(equalToConstant: 50),

            historyButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            historyButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            historyButton.widthAnchor.constraint(equalToConstant: 44),
            historyButton.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer.frame = view.bounds
        updateRectOfInterest()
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

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              captureSession.canAddInput(input) else {
            resultLabel.text = "当前设备不支持相机"
            return
        }

        captureSession.beginConfiguration()
        captureSession.sessionPreset = .high
        captureSession.addInput(input)

        guard captureSession.canAddOutput(metadataOutput) else {
            captureSession.commitConfiguration()
            resultLabel.text = "无法启用扫码识别"
            return
        }
        captureSession.addOutput(metadataOutput)
        metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
        metadataOutput.metadataObjectTypes = Constants.supportedMetadataTypes
        captureSession.commitConfiguration()

        captureDevice = device
        isSessionConfigured = true

        torchButton.isEnabled = device.hasTorch
        torchButton.alpha = device.hasTorch ? 1 : 0.4

        updateRectOfInterest()
    }

    /// 只有扫描框内才识别
    private func updateRectOfInterest() {
        guard isSessionConfigured, scanFrameView.bounds.width > 0 else { return }
        let rect = previewLayer.metadataOutputRectConverted(fromLayerRect: scanFrameView.frame)
        guard rect.width > 0, rect.height > 0, rect.maxX <= 1.01, rect.maxY <= 1.01 else { return }
        metadataOutput.rectOfInterest = rect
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

        if SettingsStore.shared.autoCopyBarcode {
            UIPasteboard.general.string = code
            resultLabel.text = "已复制：\(code)"
            Toast.show("已自动复制到剪贴板", in: view)
        } else {
            resultLabel.text = "扫描结果：\(code)"
        }

        ScanHistoryStore.shared.add(code)
        rescanButton.isHidden = false
    }

    @objc private func rescanTapped() {
        isCaptured = false
        resultLabel.text = "将条形码放入框内"
        rescanButton.isHidden = true
        startSessionIfNeeded()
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
            let imageName = on ? "flashlight.on.fill" : "flashlight.off.fill"
            torchButton.setImage(UIImage(systemName: imageName), for: .normal)
            torchButton.tintColor = on ? .systemYellow : .white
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
