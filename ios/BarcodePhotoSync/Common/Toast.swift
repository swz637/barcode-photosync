import UIKit

/// 轻量提示
enum Toast {

    static func show(_ message: String, in view: UIView, duration: TimeInterval = 1.8) {
        let label = PaddedLabel()
        label.text = message
        label.textColor = AMTheme.textPrimary
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.backgroundColor = AMTheme.elevated.withAlphaComponent(0.96)
        label.textAlignment = .center
        label.numberOfLines = 0
        label.layer.cornerRadius = 18
        label.layer.cornerCurve = .continuous
        label.layer.borderWidth = 1
        label.layer.borderColor = AMTheme.separator.cgColor
        label.clipsToBounds = true
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -56)
        ])

        UIView.animate(withDuration: 0.2) { label.alpha = 1 }
        UIView.animate(withDuration: 0.25, delay: duration, options: .curveEaseIn) {
            label.alpha = 0
        } completion: { _ in
            label.removeFromSuperview()
        }
    }
}

/// 带内边距的 Label，用于 Toast
final class PaddedLabel: UILabel {

    var insets = UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right,
                      height: size.height + insets.top + insets.bottom)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let inner = CGSize(width: size.width - insets.left - insets.right, height: size.height)
        let fitted = super.sizeThatFits(inner)
        return CGSize(width: fitted.width + insets.left + insets.right,
                      height: fitted.height + insets.top + insets.bottom)
    }
}
