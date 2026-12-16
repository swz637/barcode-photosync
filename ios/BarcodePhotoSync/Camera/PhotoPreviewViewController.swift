import UIKit

/// 照片全屏预览：缩放、删除
final class PhotoPreviewViewController: UIViewController {

    private let task: PhotoTask
    private let scrollView = UIScrollView()
    private let imageView = UIImageView()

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
        view.backgroundColor = .black
        setupScrollView()
        setupImage()
        setupNavBar()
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
        if let data = try? Data(contentsOf: url) {
            imageView.image = UIImage(data: data)
        } else if let thumbnailPath = task.thumbnailPath,
                  let image = UIImage(contentsOfFile: FileStorage.absoluteURL(for: thumbnailPath).path) {
            imageView.image = image
        }
    }

    private func setupNavBar() {
        navigationController?.setNavigationBarHidden(false, animated: false)
        navigationItem.title = task.fileName
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close,
                                                           target: self,
                                                           action: #selector(close))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .trash,
                                                            target: self,
                                                            action: #selector(deletePhoto))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    @objc private func deletePhoto() {
        let alert = UIAlertController(title: "删除这张照片？",
                                      message: "本地原图、缩略图与上传记录都会一并删除",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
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
