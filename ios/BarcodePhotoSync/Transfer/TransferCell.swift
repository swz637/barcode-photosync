import UIKit

/// 传输列表单元格
final class TransferCell: UITableViewCell {

    static let reuseID = "TransferCell"

    private let thumbnailView: UIImageView = {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.layer.cornerRadius = 12
        view.layer.cornerCurve = .continuous
        view.backgroundColor = AMTheme.elevated
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 16, weight: .semibold)
        label.textColor = AMTheme.textPrimary
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let detailLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 12.5)
        label.textColor = AMTheme.textSecondary
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let statusLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        label.textAlignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let progressView: UIProgressView = {
        let view = UIProgressView(progressViewStyle: .bar)
        view.progressTintColor = AMTheme.accentBright
        view.trackTintColor = AMTheme.textTertiary.withAlphaComponent(0.3)
        view.layer.cornerRadius = 2
        view.clipsToBounds = true
        view.isHidden = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backgroundColor = .clear
        selectionStyle = .default
        [thumbnailView, titleLabel, detailLabel, statusLabel, progressView].forEach { contentView.addSubview($0) }

        NSLayoutConstraint.activate([
            thumbnailView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            thumbnailView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            thumbnailView.widthAnchor.constraint(equalToConstant: 58),
            thumbnailView.heightAnchor.constraint(equalToConstant: 58),

            titleLabel.leadingAnchor.constraint(equalTo: thumbnailView.trailingAnchor, constant: 14),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -8),

            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            statusLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            statusLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 52),

            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            detailLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),

            progressView.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            progressView.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 6),
            progressView.heightAnchor.constraint(equalToConstant: 4)
        ])
    }

    func configure(with task: PhotoTask) {
        titleLabel.text = task.fileName

        var parts: [String] = [
            task.isVideo ? "视频" : "照片",
            "时间 \(Self.timeFormatter.string(from: task.captureTime))"
        ]
        parts.append(task.source.displayName)
        if task.localDeleted {
            parts.append("本地已清理")
        }
        if let error = task.errorMessage, task.status == .failed, !error.isEmpty {
            parts.append(error)
        }
        detailLabel.text = parts.joined(separator: " · ")

        statusLabel.text = task.status.displayName
        switch task.status {
        case .collecting: statusLabel.textColor = AMTheme.accentBright
        case .waiting: statusLabel.textColor = AMTheme.textSecondary
        case .uploading: statusLabel.textColor = AMTheme.accentBright
        case .success: statusLabel.textColor = AMTheme.success
        case .failed: statusLabel.textColor = AMTheme.danger
        }

        progressView.isHidden = task.status != .uploading
        progressView.progress = 0

        if let thumbnailPath = task.thumbnailPath,
           FileStorage.exists(thumbnailPath),
           let image = UIImage(contentsOfFile: FileStorage.absoluteURL(for: thumbnailPath).path) {
            thumbnailView.image = image
            thumbnailView.tintColor = nil
        } else {
            thumbnailView.image = UIImage(systemName: task.isVideo ? "video.fill" : "photo")
            thumbnailView.tintColor = AMTheme.textTertiary
        }
    }

    func updateProgress(_ value: Double) {
        progressView.isHidden = false
        progressView.setProgress(Float(min(1, max(0, value))), animated: true)
    }
}
