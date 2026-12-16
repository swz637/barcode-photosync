import UIKit
import AVFoundation
import Photos
import AudioToolbox

/// 相机拍照页
final class CameraViewController: UIViewController {

    // MARK: - 相机

    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let captureSession = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private var previewLayer: AVCaptureVideoPreviewLayer!
    private var videoInput: AVCaptureDeviceInput?
    private var currentPosition: AVCaptureDevice.Position = .back
    private var isSessionConfigured = false
    private var isCapturing = false

    // MARK: - UI

    private let previewView = UIView()
    private let focusRing = UIView()

    private lazy var torchButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "flashlight.off.fill"), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        button.layer.cornerRadius = 22
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(toggleTorch), for: .touchUpInside)
        return button
    }()

    private lazy var shutterButton: UIButton = {
        let button = UIButton(type: .custom)
        button.backgroundColor = .white
        button.layer.cornerRadius = 36
        button.layer.borderWidth = 4
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.5).cgColor
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(capturePhoto), for: .touchUpInside)
        return button
    }()

    private lazy var switchButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "arrow.triangle.2.circlepath.camera"), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        button.layer.cornerRadius = 22
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(switchCamera), for: .touchUpInside)
        return button
    }()

    private lazy var thumbnailButton: UIButton = {
        let button = UIButton(type: .custom)
        button.backgroundColor = UIColor.white.withAlphaComponent(0.15)
        button.layer.cornerRadius = 8
        button.layer.masksToBounds = true
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.5).cgColor
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addTarget(self, action: #selector(openLatestPreview), for: .touchUpInside)
        return button
    }()

    private var isTorchOn = false

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        title = "拍照"
        setupUI()
        setupGestures()
        requestCameraAccessIfNeeded()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(refreshThumbnail),
                                               name: PhotoQueueStore.didChangeNotification,
                                               object: nil)
        refreshThumbnail()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        startSessionIfNeeded()
        refreshThumbnail()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopSession()
        if isTorchOn { setTorch(false) }
    }

    // MARK: - UI

    private func setupUI() {
        previewView.translatesAutoresizingMaskIntoConstraints = false
        previewView.backgroundColor = .black
        view.addSubview(previewView)

        focusRing.layer.borderColor = UIColor.systemYellow.cgColor
        focusRing.layer.borderWidth = 1.5
        focusRing.layer.cornerRadius = 4
        focusRing.isHidden = true
        focusRing.frame = CGRect(x: 0, y: 0, width: 70, height: 70)

        [torchButton, thumbnailButton, shutterButton, switchButton].forEach { view.addSubview($0) }

        NSLayoutConstraint.activate([
            previewView.topAnchor.constraint(equalTo: view.topAnchor),
            previewView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            previewView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            torchButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            torchButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            torchButton.widthAnchor.constraint(equalToConstant: 44),
            torchButton.heightAnchor.constraint(equalToConstant: 44),

            shutterButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            shutterButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -32),
            shutterButton.widthAnchor.constraint(equalToConstant: 72),
            shutterButton.heightAnchor.constraint(equalToConstant: 72),

            thumbnailButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 30),
            thumbnailButton.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
            thumbnailButton.widthAnchor.constraint(equalToConstant: 52),
            thumbnailButton.heightAnchor.constraint(equalToConstant: 52),

            switchButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -30),
            switchButton.centerYAnchor.constraint(equalTo: shutterButton.centerYAnchor),
            switchButton.widthAnchor.constraint(equalToConstant: 44),
            switchButton.heightAnchor.constraint(equalToConstant: 44)
        ])
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTapFocus(_:)))
        previewView.addGestureRecognizer(tap)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        previewView.addGestureRecognizer(pinch)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = previewView.bounds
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

    // MARK: - 会话配置

    private func configureSessionIfNeeded() {
        guard !isSessionConfigured else { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: currentPosition),
              let input = try? AVCaptureDeviceInput(device: device) else {
            Toast.show("当前设备不支持相机", in: view)
            return
        }

        captureSession.beginConfiguration()
        captureSession.sessionPreset = .photo
        if captureSession.canAddInput(input) {
            captureSession.addInput(input)
            videoInput = input
        }
        if captureSession.canAddOutput(photoOutput) {
            captureSession.addOutput(photoOutput)
            photoOutput.isHighResolutionCaptureEnabled = true
        }
        captureSession.commitConfiguration()

        isSessionConfigured = true

        previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.frame = previewView.bounds
        previewView.layer.insertSublayer(previewLayer, at: 0)

        torchButton.isEnabled = device.hasTorch
        torchButton.alpha = device.hasTorch ? 1 : 0.4

        startSessionIfNeeded()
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

    // MARK: - 对焦与变焦

    @objc private func handleTapFocus(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: previewView)
        showFocusRing(at: point)
        focus(at: point)
    }

    private func showFocusRing(at point: CGPoint) {
        focusRing.isHidden = false
        focusRing.center = point
        focusRing.transform = CGAffineTransform(scaleX: 1.4, y: 1.4)
        focusRing.alpha = 1
        previewView.addSubview(focusRing)

        UIView.animate(withDuration: 0.25, animations: {
            self.focusRing.transform = .identity
        }, completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 0.5, animations: {
                self.focusRing.alpha = 0
            }, completion: { _ in
                self.focusRing.isHidden = true
            })
        })
    }

    private func focus(at point: CGPoint) {
        guard let device = videoInput?.device, device.isFocusPointOfInterestSupported else { return }
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: point)
        do {
            try device.lockForConfiguration()
            device.focusPointOfInterest = devicePoint
            device.focusMode = .autoFocus
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = devicePoint
                device.exposureMode = .autoExpose
            }
            device.unlockForConfiguration()
        } catch {
            // 对焦失败不影响拍摄
        }
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard let device = videoInput?.device else { return }

        switch gesture.state {
        case .began:
            pinchBaseZoom = device.videoZoomFactor
        case .changed:
            let maxZoom = min(device.activeFormat.videoMaxZoomFactor, 5.0)
            let target = pinchBaseZoom * gesture.scale
            let clamped = max(1.0, min(maxZoom, target))
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
            } catch {
                // 忽略
            }
        default:
            break
        }
    }

    private var pinchBaseZoom: CGFloat = 1.0

    // MARK: - 手电筒 / 切换摄像头

    @objc private func toggleTorch() {
        setTorch(!isTorchOn)
    }

    private func setTorch(_ on: Bool) {
        guard let device = videoInput?.device, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
            isTorchOn = on
            torchButton.setImage(UIImage(systemName: on ? "flashlight.on.fill" : "flashlight.off.fill"),
                                 for: .normal)
            torchButton.tintColor = on ? .systemYellow : .white
        } catch {
            Toast.show("手电筒不可用", in: view)
        }
    }

    @objc private func switchCamera() {
        guard isSessionConfigured else { return }
        let target: AVCaptureDevice.Position = currentPosition == .back ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: target),
              let input = try? AVCaptureDeviceInput(device: device) else { return }

        if isTorchOn { setTorch(false) }

        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.captureSession.beginConfiguration()
            if let current = self.videoInput {
                self.captureSession.removeInput(current)
            }
            if self.captureSession.canAddInput(input) {
                self.captureSession.addInput(input)
                self.videoInput = input
                self.currentPosition = target
            } else if let current = self.videoInput {
                self.captureSession.addInput(current)
            }
            self.captureSession.commitConfiguration()

            DispatchQueue.main.async {
                let hasTorch = self.videoInput?.device.hasTorch ?? false
                self.torchButton.isEnabled = hasTorch
                self.torchButton.alpha = hasTorch ? 1 : 0.4
            }
        }
    }

    // MARK: - 拍照

    @objc private func capturePhoto() {
        guard isSessionConfigured, !isCapturing else { return }

        if let available = FileStorage.availableDiskSpace(), available < 50 * 1024 * 1024 {
            Toast.show("可用存储空间不足，请先清理", in: view)
            return
        }

        isCapturing = true
        animateShutter()

        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.isHighResolutionPhotoEnabled = true
        if let device = videoInput?.device, device.hasTorch, isTorchOn {
            settings.flashMode = .on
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

    /// 保存照片并生成队列任务
    private func persist(image: UIImage) {
        let compress = SettingsStore.shared.compressBeforeUpload
        guard let data = ImageCompressor.encodeJPEG(image, compress: compress) else {
            Toast.show("照片编码失败", in: view)
            return
        }

        let fileName = FileStorage.newFileName()
        let relativePath: String
        do {
            relativePath = try FileStorage.saveJPEG(data, fileName: fileName)
        } catch {
            Toast.show("照片保存失败", in: view)
            return
        }

        let thumbnailPath = FileStorage.saveThumbnail(from: image, fileName: fileName)
        let fileURL = FileStorage.absoluteURL(for: relativePath)

        let task = PhotoTask(id: UUID().uuidString,
                             fileName: (relativePath as NSString).lastPathComponent,
                             localPath: relativePath,
                             thumbnailPath: thumbnailPath,
                             fileSize: data.count,
                             createTime: Date(),
                             captureTime: Date(),
                             source: .app,
                             status: .waiting,
                             retryCount: 0,
                             sha256: UploadService.sha256(of: fileURL) ?? "",
                             uploadedTime: nil,
                             localDeleted: false,
                             errorMessage: nil)

        guard PhotoQueueStore.shared.add(task) else {
            FileStorage.delete(relativePath: relativePath)
            FileStorage.delete(relativePath: thumbnailPath)
            Toast.show("待传队列已满（\(Constants.queueLimit) 条），请先清理", in: view)
            return
        }

        if SettingsStore.shared.saveToPhotoLibrary {
            saveToPhotoLibrary(image)
        }

        if SettingsStore.shared.autoUploadAfterCapture {
            TransferManager.shared.upload(id: task.id)
        }

        UINotificationFeedbackGenerator().notificationOccurred(.success)
        refreshThumbnail()
    }

    private func saveToPhotoLibrary(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
        }
    }

    // MARK: - 缩略图与预览

    @objc private func refreshThumbnail() {
        let latest = PhotoQueueStore.shared.all().first
        thumbnailButton.setImage(nil, for: .normal)
        thumbnailButton.subviews.forEach { $0.removeFromSuperview() }

        guard let latest,
              let thumbnailPath = latest.thumbnailPath,
              FileStorage.exists(thumbnailPath),
              let image = UIImage(contentsOfFile: FileStorage.absoluteURL(for: thumbnailPath).path) else {
            let placeholder = UIImageView(image: UIImage(systemName: "photo"))
            placeholder.tintColor = UIColor.white.withAlphaComponent(0.6)
            placeholder.contentMode = .scaleAspectFit
            placeholder.frame = CGRect(x: 12, y: 12, width: 28, height: 28)
            thumbnailButton.addSubview(placeholder)
            return
        }

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.frame = thumbnailButton.bounds
        imageView.isUserInteractionEnabled = false
        thumbnailButton.addSubview(imageView)
    }

    @objc private func openLatestPreview() {
        guard let latest = PhotoQueueStore.shared.all().first,
              FileStorage.exists(latest.localPath) else {
            // 没有本地原图（已清理）时跳到传输页
            tabBarController?.selectedIndex = 2
            return
        }
        let controller = PhotoPreviewViewController(task: latest)
        let nav = UINavigationController(rootViewController: controller)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension CameraViewController: AVCapturePhotoCaptureDelegate {

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        isCapturing = false

        guard error == nil,
              let data = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else {
            Toast.show("拍照失败，请重试", in: view)
            return
        }
        persist(image: image)
    }
}
