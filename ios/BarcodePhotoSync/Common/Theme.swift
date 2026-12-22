import UIKit

/// Apple Music 浅色风格视觉规范：白色底、醒目的大标题、圆角卡片与红粉渐变强调色。
enum AMTheme {

    static let background = UIColor(red: 0.965, green: 0.965, blue: 0.973, alpha: 1)
    static let surface = UIColor.white
    static let elevated = UIColor(red: 0.925, green: 0.925, blue: 0.941, alpha: 1)
    static let field = UIColor(red: 0.945, green: 0.945, blue: 0.957, alpha: 1)

    static let accent = UIColor(red: 0.976, green: 0.125, blue: 0.267, alpha: 1)
    static let accentBright = UIColor(red: 0.980, green: 0.188, blue: 0.341, alpha: 1)
    static let accentPink = UIColor(red: 0.890, green: 0.145, blue: 0.490, alpha: 1)
    static let accentPurple = UIColor(red: 0.460, green: 0.220, blue: 0.740, alpha: 1)
    static let success = UIColor(red: 0.063, green: 0.604, blue: 0.318, alpha: 1)
    static let warning = UIColor(red: 0.741, green: 0.412, blue: 0.059, alpha: 1)
    static let danger = UIColor(red: 0.820, green: 0.130, blue: 0.200, alpha: 1)

    static let textPrimary = UIColor(red: 0.075, green: 0.075, blue: 0.090, alpha: 1)
    static let textSecondary = UIColor(red: 0.360, green: 0.360, blue: 0.400, alpha: 1)
    static let textTertiary = UIColor(red: 0.570, green: 0.570, blue: 0.610, alpha: 1)
    static let separator = UIColor(white: 0, alpha: 0.095)
    static let glass = UIColor.white.withAlphaComponent(0.86)

    static let onHeroPrimary = UIColor.white
    static let onHeroSecondary = UIColor.white.withAlphaComponent(0.84)
    static let onHeroTertiary = UIColor.white.withAlphaComponent(0.30)
    static let onHeroWarning = UIColor(red: 1.000, green: 0.900, blue: 0.640, alpha: 1)

    static let heroGradient = [accentBright, accent, accentPurple]
    static let softGradient = [accent, accentPink]
    static let cardRadius: CGFloat = 24

    static func displayFont(_ size: CGFloat) -> UIFont {
        .systemFont(ofSize: size, weight: .heavy)
    }

    static func sectionFont(_ size: CGFloat) -> UIFont {
        .systemFont(ofSize: size, weight: .bold)
    }

    static let navTitleFont = UIFont.systemFont(ofSize: 17, weight: .semibold)
    static let buttonFont = UIFont.systemFont(ofSize: 16, weight: .bold)
    static let bodyFont = UIFont.systemFont(ofSize: 15, weight: .regular)
    static let captionFont = UIFont.systemFont(ofSize: 13, weight: .medium)
}

/// 自动跟随 Auto Layout 尺寸的渐变背景视图。
final class AMGradientView: UIView {

    override class var layerClass: AnyClass { CAGradientLayer.self }

    var gradientLayer: CAGradientLayer { layer as! CAGradientLayer }

    init(colors: [UIColor],
         startPoint: CGPoint = CGPoint(x: 0, y: 0),
         endPoint: CGPoint = CGPoint(x: 1, y: 1)) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        gradientLayer.colors = colors.map { $0.cgColor }
        gradientLayer.startPoint = startPoint
        gradientLayer.endPoint = endPoint
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// 渐变描边 + 柔光的扫描框。
final class AMGradientBorderView: UIView {

    private let gradientLayer = CAGradientLayer()
    private let shapeLayer = CAShapeLayer()

    var borderWidth: CGFloat = 3 {
        didSet {
            shapeLayer.lineWidth = borderWidth
            setNeedsLayout()
        }
    }

    var cornerRadius: CGFloat = 28 {
        didSet { setNeedsLayout() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        gradientLayer.startPoint = CGPoint(x: 0, y: 0)
        gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        gradientLayer.colors = [AMTheme.accentBright, AMTheme.accent, AMTheme.accentPink].map { $0.cgColor }
        shapeLayer.fillColor = UIColor.clear.cgColor
        shapeLayer.strokeColor = UIColor.white.cgColor
        shapeLayer.lineWidth = borderWidth
        shapeLayer.lineCap = .round
        shapeLayer.lineJoin = .round
        gradientLayer.mask = shapeLayer
        layer.addSublayer(gradientLayer)

        layer.shadowColor = AMTheme.accent.cgColor
        layer.shadowOpacity = 0.45
        layer.shadowRadius = 18
        layer.shadowOffset = .zero
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
        shapeLayer.frame = bounds
        let inset = borderWidth / 2
        let path = UIBezierPath(
            roundedRect: bounds.insetBy(dx: inset, dy: inset),
            cornerRadius: cornerRadius
        )
        shapeLayer.path = path.cgPath
    }
}

/// 控制器和相机浮层共用的小组件工厂。
enum AMButton {

    static func image(_ name: String,
                      pointSize: CGFloat = 18,
                      weight: UIImage.SymbolWeight = .semibold) -> UIImage? {
        UIImage(systemName: name,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight))
    }

    static func circle(symbol: String,
                       diameter: CGFloat = 52,
                       label: String? = nil) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = AMTheme.glass
        configuration.baseForegroundColor = AMTheme.textPrimary
        configuration.image = image(symbol, pointSize: diameter * 0.34)
        configuration.cornerStyle = .capsule
        configuration.background.strokeColor = AMTheme.separator
        configuration.background.strokeWidth = 0.8
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: diameter * 0.28,
            leading: diameter * 0.28,
            bottom: diameter * 0.28,
            trailing: diameter * 0.28
        )
        let button = UIButton(configuration: configuration)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.14
        button.layer.shadowRadius = 10
        button.layer.shadowOffset = CGSize(width: 0, height: 3)
        button.widthAnchor.constraint(equalToConstant: diameter).isActive = true
        button.heightAnchor.constraint(equalToConstant: diameter).isActive = true
        button.accessibilityLabel = label
        return button
    }

    static func primary(title: String,
                        symbol: String? = nil,
                        height: CGFloat = 50) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.image = symbol.flatMap { image($0, pointSize: 16) }
        configuration.imagePadding = 8
        configuration.baseBackgroundColor = AMTheme.accent
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: 18, bottom: 0, trailing: 18
        )
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var attributes = $0
            attributes.font = AMTheme.buttonFont
            return attributes
        }

        let button = UIButton(configuration: configuration)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: height).isActive = true
        return button
    }

    static func secondary(title: String,
                          symbol: String? = nil,
                          height: CGFloat = 50) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.image = symbol.flatMap { image($0, pointSize: 16) }
        configuration.imagePadding = 8
        configuration.baseBackgroundColor = AMTheme.elevated
        configuration.baseForegroundColor = AMTheme.textPrimary
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: 18, bottom: 0, trailing: 18
        )
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var attributes = $0
            attributes.font = AMTheme.buttonFont
            return attributes
        }

        let button = UIButton(configuration: configuration)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.heightAnchor.constraint(equalToConstant: height).isActive = true
        return button
    }
}
