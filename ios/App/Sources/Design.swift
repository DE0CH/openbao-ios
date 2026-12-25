import UIKit

/// Native Apple HIG iOS design tokens and reusable components for OpenBao.
/// Uses semantic system grouped surfaces, continuous rounded corners, SF Symbols,
/// OpenBao emerald accent, and native UIKit bars & button configurations.
enum Design {
    // MARK: - Semantic Surfaces & Ink (Light + Dark)
    static let ground = UIColor.systemGroupedBackground
    static let panel = UIColor.secondarySystemGroupedBackground
    static let fieldBg = UIColor.tertiarySystemFill
    static let ink = UIColor.label
    static let muted = UIColor.secondaryLabel
    static let tertiary = UIColor.tertiaryLabel
    static let rule = UIColor.separator

    // MARK: - Brand & Semantic Colours
    static let accent = dynamicColor(light: 0x0F9D68, dark: 0x2DD496)
    static let accentSoft = dynamicColor(light: 0x0F9D68, dark: 0x2DD496, alpha: 0.14)

    static let statusOk = UIColor.systemGreen
    static let statusOkBg = UIColor.systemGreen.withAlphaComponent(0.14)

    static let statusWarn = UIColor.systemOrange
    static let statusWarnText = dynamicColor(light: 0xB25000, dark: 0xFF9F0A)
    static let statusWarnBg = UIColor.systemOrange.withAlphaComponent(0.14)

    static let statusBad = UIColor.systemRed
    static let statusBadBg = UIColor.systemRed.withAlphaComponent(0.13)

    static let statusInfo = UIColor.systemBlue
    static let statusInfoBg = UIColor.systemBlue.withAlphaComponent(0.13)

    // MARK: - Typography (SF Pro + SF Mono)
    static let fontCaption = UIFont.systemFont(ofSize: 12, weight: .medium)
    static let fontLabel = UIFont.systemFont(ofSize: 13, weight: .regular)
    static let fontLabelBold = UIFont.systemFont(ofSize: 13, weight: .semibold)
    static let fontBody = UIFont.systemFont(ofSize: 15, weight: .regular)
    static let fontControl = UIFont.systemFont(ofSize: 15, weight: .semibold)
    static let fontCardTitle = UIFont.systemFont(ofSize: 17, weight: .semibold)
    static let fontFigure = UIFont.monospacedDigitSystemFont(ofSize: 18, weight: .semibold)
    static let fontHeadline = UIFont.systemFont(ofSize: 22, weight: .bold)
    static let fontBig = UIFont.monospacedDigitSystemFont(ofSize: 30, weight: .bold)
    static let fontMono = UIFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
    static let fontMonoBold = UIFont.monospacedSystemFont(ofSize: 13.5, weight: .semibold)
    static let fontMonoSmall = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    static let cardRadius: CGFloat = 16.0
    static let innerRadius: CGFloat = 12.0
    static let minTouch: CGFloat = 44.0

    static func dynamicColor(light: UInt32, dark: UInt32, alpha: CGFloat = 1.0) -> UIColor {
        UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: alpha
            )
        }
    }

    // MARK: - Native UIKit Chrome

    static func styleNavBar(_ navBar: UINavigationBar, prefersLargeTitles: Bool = true) {
        navBar.prefersLargeTitles = prefersLargeTitles
        navBar.tintColor = accent
    }

    static func styleTabBar(_ tabBar: UITabBar) {
        tabBar.tintColor = accent
    }

    // MARK: - Reusable Native Surfaces & Controls

    static func makeCard() -> UIView {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.backgroundColor = panel
        v.layer.cornerRadius = cardRadius
        v.layer.cornerCurve = .continuous
        return v
    }

    static func makeSeparator() -> UIView {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.backgroundColor = rule
        v.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale).isActive = true
        return v
    }

    static func makeSectionHeader(_ title: String) -> UILabel {
        let l = UILabel()
        l.translatesAutoresizingMaskIntoConstraints = false
        l.text = title.uppercased()
        l.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        l.textColor = muted
        return l
    }

    static func makeIconWell(systemName: String, color: UIColor, size: CGFloat = 32) -> UIView {
        let box = UIView()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.backgroundColor = color.withAlphaComponent(0.14)
        box.layer.cornerRadius = size * 0.28
        box.layer.cornerCurve = .continuous

        let cfg = UIImage.SymbolConfiguration(pointSize: size * 0.48, weight: .semibold)
        let iv = UIImageView(image: UIImage(systemName: systemName, withConfiguration: cfg))
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.tintColor = color
        iv.contentMode = .scaleAspectFit
        box.addSubview(iv)

        NSLayoutConstraint.activate([
            box.widthAnchor.constraint(equalToConstant: size),
            box.heightAnchor.constraint(equalToConstant: size),
            iv.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: box.centerYAnchor)
        ])
        return box
    }

    static func makeAppIconView(size: CGFloat = 76) -> UIView {
        let shadowWrap = UIView()
        shadowWrap.translatesAutoresizingMaskIntoConstraints = false
        shadowWrap.layer.shadowColor = UIColor.black.cgColor
        shadowWrap.layer.shadowOpacity = 0.16
        shadowWrap.layer.shadowOffset = CGSize(width: 0, height: 8)
        shadowWrap.layer.shadowRadius = 16

        let iv = UIImageView(image: UIImage(named: "BrandIcon"))
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.layer.cornerRadius = size * 0.23
        iv.layer.cornerCurve = .continuous
        iv.backgroundColor = accent
        shadowWrap.addSubview(iv)

        NSLayoutConstraint.activate([
            shadowWrap.widthAnchor.constraint(equalToConstant: size),
            shadowWrap.heightAnchor.constraint(equalToConstant: size),
            iv.topAnchor.constraint(equalTo: shadowWrap.topAnchor),
            iv.bottomAnchor.constraint(equalTo: shadowWrap.bottomAnchor),
            iv.leadingAnchor.constraint(equalTo: shadowWrap.leadingAnchor),
            iv.trailingAnchor.constraint(equalTo: shadowWrap.trailingAnchor)
        ])
        return shadowWrap
    }

    static func styleTextField(_ tf: UITextField, placeholder: String, mono: Bool = false) {
        tf.translatesAutoresizingMaskIntoConstraints = false
        tf.placeholder = placeholder
        tf.font = mono ? fontMono : fontBody
        tf.textColor = ink
        tf.tintColor = accent
        tf.backgroundColor = fieldBg
        tf.layer.cornerRadius = innerRadius
        tf.layer.cornerCurve = .continuous
        tf.layer.borderWidth = 0
        let pad = UIView(frame: CGRect(x: 0, y: 0, width: 14, height: 44))
        tf.leftView = pad
        tf.leftViewMode = .always
        tf.clearButtonMode = .whileEditing
        tf.heightAnchor.constraint(greaterThanOrEqualToConstant: minTouch).isActive = true
    }

    enum ButtonStyle {
        case primary
        case approve
        case tinted
        case secondary
        case danger
        case dangerTinted
        case plain
    }

    static func makeButton(
        title: String,
        systemImage: String? = nil,
        style: ButtonStyle = .primary,
        compact: Bool = false
    ) -> UIButton {
        var config: UIButton.Configuration
        switch style {
        case .primary, .approve:
            config = .filled()
            config.baseBackgroundColor = accent
            config.baseForegroundColor = .white
        case .tinted:
            config = .tinted()
            config.baseBackgroundColor = accent
            config.baseForegroundColor = accent
        case .secondary:
            config = .gray()
            config.baseForegroundColor = ink
        case .danger:
            config = .filled()
            config.baseBackgroundColor = statusBad
            config.baseForegroundColor = .white
        case .dangerTinted:
            config = .tinted()
            config.baseBackgroundColor = statusBad
            config.baseForegroundColor = statusBad
        case .plain:
            config = .plain()
            config.baseForegroundColor = accent
        }

        config.cornerStyle = .large
        config.title = title
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = UIFont.systemFont(ofSize: compact ? 14 : 15, weight: .semibold)
            return out
        }
        if let sym = systemImage {
            let symCfg = UIImage.SymbolConfiguration(pointSize: compact ? 13 : 14, weight: .semibold)
            config.image = UIImage(systemName: sym, withConfiguration: symCfg)
            config.imagePadding = 6
        }
        config.contentInsets = compact
            ? NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
            : NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)

        let btn = UIButton(configuration: config)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(greaterThanOrEqualToConstant: compact ? 38 : minTouch).isActive = true
        return btn
    }
}

/// Rounded capsule badge for status, HTTP operation, or security labels.
final class PillBadge: UILabel {
    private let insets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)

    init(text: String, bg: UIColor, fg: UIColor) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        self.text = text
        self.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        self.backgroundColor = bg
        self.textColor = fg
        self.clipsToBounds = true
        self.layer.cornerCurve = .continuous
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2.0
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right, height: s.height + insets.top + insets.bottom)
    }
}

/// Non-blocking floating frosted capsule HUD for copy / approve / deny confirmations.
enum ToastBanner {
    private static var currentView: UIView?

    static func show(_ message: String, isError: Bool = false, in window: UIWindow? = nil) {
        DispatchQueue.main.async {
            let targetWindow = window ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                .first { $0.isKeyWindow }
            guard let host = targetWindow else { return }

            currentView?.removeFromSuperview()

            let container = UIView()
            container.translatesAutoresizingMaskIntoConstraints = false
            container.isUserInteractionEnabled = false
            container.accessibilityIdentifier = "toast-banner"
            container.layer.shadowColor = UIColor.black.cgColor
            container.layer.shadowOpacity = 0.18
            container.layer.shadowOffset = CGSize(width: 0, height: 6)
            container.layer.shadowRadius = 16

            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
            blur.translatesAutoresizingMaskIntoConstraints = false
            blur.clipsToBounds = true
            blur.layer.cornerRadius = 22
            blur.layer.cornerCurve = .continuous
            blur.layer.borderWidth = 0.5
            blur.layer.borderColor = UIColor.separator.cgColor
            container.addSubview(blur)

            let iconCfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            let iconName = isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
            let iconView = UIImageView(image: UIImage(systemName: iconName, withConfiguration: iconCfg))
            iconView.tintColor = isError ? Design.statusBad : Design.accent
            iconView.setContentHuggingPriority(.required, for: .horizontal)

            let label = UILabel()
            label.text = message
            label.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
            label.textColor = Design.ink
            label.numberOfLines = 2

            let row = UIStackView(arrangedSubviews: [iconView, label])
            row.translatesAutoresizingMaskIntoConstraints = false
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = 8
            blur.contentView.addSubview(row)

            host.addSubview(container)
            currentView = container

            NSLayoutConstraint.activate([
                container.centerXAnchor.constraint(equalTo: host.safeAreaLayoutGuide.centerXAnchor),
                container.leadingAnchor.constraint(greaterThanOrEqualTo: host.safeAreaLayoutGuide.leadingAnchor, constant: 20),
                container.trailingAnchor.constraint(lessThanOrEqualTo: host.safeAreaLayoutGuide.trailingAnchor, constant: -20),
                container.bottomAnchor.constraint(equalTo: host.safeAreaLayoutGuide.bottomAnchor, constant: -62),

                blur.topAnchor.constraint(equalTo: container.topAnchor),
                blur.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                blur.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                blur.trailingAnchor.constraint(equalTo: container.trailingAnchor),

                row.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 11),
                row.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -11),
                row.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 16),
                row.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -16)
            ])

            container.alpha = 0
            container.transform = CGAffineTransform(translationX: 0, y: 12)
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut]) {
                container.alpha = 1
                container.transform = .identity
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                if currentView === container {
                    UIView.animate(withDuration: 0.22, animations: {
                        container.alpha = 0
                    }) { _ in
                        if currentView === container {
                            container.removeFromSuperview()
                            currentView = nil
                        }
                    }
                }
            }
        }
    }
}
