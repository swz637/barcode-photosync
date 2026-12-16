import UIKit

/// 传输列表单元格
final class TransferCell: UITableViewCell {

    static let reuseID = "TransferCell"

    private let thumbnailView: UIImageView = {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.layer.cornerRadius = 8
        view.backgroundColor = .secondarySystemBackground
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .label
        label.lineBreakMode = .byTruncatingMiddle
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let detailLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 12)
        label.textColor = .secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let statusLabel: UILabel = {
        let label = UILabel()
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textAlignment = .right
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let progressView: UIProgressView = {
        let view = UIProgressView(progressViewStyle: .bar)
        view.progressTintColor = .systemGreen
        view.trackTintColor = .tertiarySystemFill
        view.layer.cornerRadius = 1.5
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
        [thumbnailView, titleLabel, detailLabel, statusLabel, progressView].forEach { contentView.addSubview($0) }

        NSLayoutConstraint.activate([
            thumbnailView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            thumbnailView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            thumbnailView.widthAnchor.constraint(equalToConstant: 52),
            thumbnailView.heightAnchor.constraint(equalToConstant: 52),

            titleLabel.leadingAnchor.constraint(equalTo: thumbnailView.trailingAnchor, constant: 16),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusLabel.leadingAnchor, constant: -8),

            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            statusLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            statusLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 56),

            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            detailLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            progressView.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            progressView.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 6),
            progressView.heightAnchor.constraint(equalToConstant: 3)
        ])
    }

    func configure(with task: PhotoTask) {
        titleLabel.text = task.fileName

        var parts: [String] = ["拍摄 \(Self.timeFormatter.string(from: task.captureTime))"]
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
        case .waiting: statusLabel.textColor = .secondaryLabel
        case .uploading: statusLabel.textColor = .systemBlue
        case .success: statusLabel.textColor = .systemGreen
        case .failed: statusLabel.textColor = .systemRed
        }

        progressView.isHidden = task.status != .uploading
        progressView.progress = 0

        if let thumbnailPath = task.thumbnailPath,
           FileStorage.exists(thumbnailPath),
           let image = UIImage(contentsOfFile: FileStorage.absoluteURL(for: thumbnailPath).path) {
            thumbnailView.image = image
            thumbnailView.tintColor = nil
        } else {
            thumbnailView.image = UIImage(systemName: "photo")
            thumbnailView.tintColor = .tertiaryLabel
        }
    }

    func updateProgress(_ value: Double) {
        progressView.isHidden = false
        progressView.setProgress(Float(min(1, max(0, value))), animated: true)
    }
}
