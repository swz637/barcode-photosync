import UIKit
import AVKit

/// 照片/视频全屏预览：Apple Music「正在播放」风格的沉浸式背景。
final class PhotoPreviewViewController: UIViewController {

    private let task: PhotoTask
    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let backdropImageView = UIImageView()
    private var player: AVPlayer?

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = AMTheme.sectionFont(24)
        label.textColor = AMTheme.textPrimary
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let detailLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = AMTheme.textSecondary
        label.textAlignment = .center
        label.numberOfLines = 2
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    init(task: PhotoTask) {
        self.task = task
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = AMTheme.background
        setupBackdrop()

        if task.isVideo, FileStorage.exists(task.localPath) {
            setupVideoPlayer()
        } else {
            setupScrollView()
            setupImage()
        }
        setupBottomInfo()
        setupNavBar()
    }

    private func setupBackdrop() {
        backdropImageView.contentMode = .scaleAspectFill
        backdropImageView.clipsToBounds = true
        backdropImageView.alpha = 0.55
        backdropImageView.frame = view.bounds
        backdropImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backdropImageView.image = thumbnailImage()
        view.addSubview(backdropImageView)

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterialLight))
        blur.frame = view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(blur)

        let dim = UIView()
        dim.backgroundColor = UIColor.white.withAlphaComponent(0.28)
        dim.frame = view.bounds
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(dim)
    }

    private func setupScrollView() {
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.delegate = self
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        view.addSubview(scrollView)
    }

    private func setupImage() {
        imageView.frame = scrollView.bounds
        imageView.contentMode = .scaleAspectFit
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.addSubview(imageView)

        let url = FileStorage.absoluteURL(for: task.localPath)
        var image: UIImage?
        if let data = try? Data(contentsOf: url) {
            image = UIImage(data: data)
        } else {
            image = thumbnailImage()
        }
        imageView.image = image
        backdropImageView.image = image
    }

    private func setupVideoPlayer() {
        let player = AVPlayer(url: task.fileURL)
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        controller.view.backgroundColor = .black
        controller.view.layer.cornerRadius = 26
        controller.view.layer.cornerCurve = .continuous
        controller.view.clipsToBounds = true

        addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            controller.view.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -110)
        ])
        controller.didMove(toParent: self)
        self.player = player
    }

    private func setupBottomInfo() {
        let gradient = AMGradientView(
            colors: [UIColor.white.withAlphaComponent(0), UIColor.white.withAlphaComponent(0.96)],
            startPoint: CGPoint(x: 0.5, y: 0),
            endPoint: CGPoint(x: 0.5, y: 1)
        )
        gradient.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(gradient)
        view.addSubview(titleLabel)
        view.addSubview(detailLabel)

        titleLabel.text = task.fileName
        let size = ByteCountFormatter.string(fromByteCount: Int64(task.fileSize), countStyle: .file)
        let media = task.isVideo ? "视频" : "照片"
        detailLabel.text = "\(task.status.displayName) · \(media) · \(task.source.displayName) · \(size)"

        NSLayoutConstraint.activate([
            gradient.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            gradient.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            gradient.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            gradient.heightAnchor.constraint(equalToConstant: 250),

            detailLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            detailLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            detailLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),

            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            titleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            titleLabel.bottomAnchor.constraint(equalTo: detailLabel.topAnchor, constant: -4)
        ])
    }

    private func setupNavBar() {
        navigationController?.setNavigationBarHidden(false, animated: false)
        navigationController?.navigationBar.prefersLargeTitles = false
        navigationItem.title = ""
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close,
                                                           target: self,
                                                           action: #selector(close))
        navigationItem.leftBarButtonItem?.tintColor = AMTheme.textPrimary
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .trash,
                                                            target: self,
                                                            action: #selector(deletePhoto))
        navigationItem.rightBarButtonItem?.tintColor = AMTheme.accent
    }

    private func thumbnailImage() -> UIImage? {
        guard let thumbnailPath = task.thumbnailPath, FileStorage.exists(thumbnailPath) else {
            return nil
        }
        return UIImage(contentsOfFile: FileStorage.absoluteURL(for: thumbnailPath).path)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        player?.pause()
    }

    @objc private func close() {
        player?.pause()
        dismiss(animated: true)
    }

    @objc private func deletePhoto() {
        let alert = UIAlertController(title: "删除这条记录？",
                                      message: "本地文件、缩略图与上传记录都会一并删除",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.player?.pause()
            PhotoQueueStore.shared.remove(ids: [self.task.id], deleteFiles: true)
            self.dismiss(animated: true)
        })
        present(alert, animated: true)
    }
}

// MARK: - UIScrollViewDelegate

extension PhotoPreviewViewController: UIScrollViewDelegate {

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }
}
