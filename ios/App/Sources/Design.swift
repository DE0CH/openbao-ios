import UIKit

/// Swiss / square-edge house design system (deyao-web-design):
/// Zero border-radius, flat surfaces, 1px shared rules, flight-deck status colours.
enum Design {
    // MARK: - Surface & Ink Tokens (Light + Dark)
    static let ground = dynamicColor(light: 0xEEF0F2, dark: 0x111315)
    static let panel = dynamicColor(light: 0xFFFFFF, dark: 0x1A1D20)
    static let ink = dynamicColor(light: 0x14171A, dark: 0xE8EAEC)
    static let muted = dynamicColor(light: 0x59626B, dark: 0x9EA6AE)
    static let rule = dynamicColor(light: 0xD3D8DD, dark: 0x33393F)
    static let onInk = dynamicColor(light: 0xFFFFFF, dark: 0x111315)

    // MARK: - Flight-Deck Status Colours
    static let statusBad = dynamicColor(light: 0xC8102E, dark: 0xFF4D5A)
    static let statusBadBg = dynamicColor(light: 0xFCE8EB, dark: 0x3A141A)
    static let statusWarn = dynamicColor(light: 0xF2A900, dark: 0xFFB81C)
    static let statusWarnText = dynamicColor(light: 0x7A5000, dark: 0xFFB81C)
    static let statusWarnBg = dynamicColor(light: 0xFEF5DC, dark: 0x332609)
    static let statusOk = dynamicColor(light: 0x00774A, dark: 0x3CC48A)
    static let statusOkBg = dynamicColor(light: 0xE5F4EE, dark: 0x0E2B20)
    static let statusInfo = dynamicColor(light: 0x005EB8, dark: 0x5AA9FF)
    static let statusInfoBg = dynamicColor(light: 0xE6F0FA, dark: 0x0F2438)
    static let statusBlind = dynamicColor(light: 0xA3138F, dark: 0xF472D0)
    static let statusBlindBg = dynamicColor(light: 0xF7E5F4, dark: 0x33122E)

    // MARK: - Type Scale (deyao-web-design 5-step scale + monospace)
    static let fontLabel = UIFont.systemFont(ofSize: 13, weight: .medium)
    static let fontBody = UIFont.systemFont(ofSize: 15, weight: .regular)
    static let fontControl = UIFont.systemFont(ofSize: 15, weight: .semibold)
    static let fontFigure = UIFont.monospacedDigitSystemFont(ofSize: 18, weight: .bold)
    static let fontHeadline = UIFont.systemFont(ofSize: 22, weight: .bold)
    static let fontBig = UIFont.monospacedDigitSystemFont(ofSize: 30, weight: .bold)
    static let fontMono = UIFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
    static let fontMonoBold = UIFont.monospacedSystemFont(ofSize: 13.5, weight: .semibold)
    static let fontMonoSmall = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    static let ruleWidth: CGFloat = 1.0
    static let minTouch: CGFloat = 44.0

    static func dynamicColor(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1.0
            )
        }
    }

    static func makeRule() -> UIView {
        let v = UIView()
        v.backgroundColor = rule
        v.translatesAutoresizingMaskIntoConstraints = false
        return v
    }

    static func styleNavBar(_ navBar: UINavigationBar) {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = panel
        appearance.shadowColor = rule
        appearance.titleTextAttributes = [
            .foregroundColor: ink,
            .font: UIFont.systemFont(ofSize: 17, weight: .bold)
        ]
        appearance.largeTitleTextAttributes = [
            .foregroundColor: ink,
            .font: fontHeadline
        ]
        navBar.standardAppearance = appearance
        navBar.scrollEdgeAppearance = appearance
        navBar.compactAppearance = appearance
        navBar.tintColor = ink
    }

    static func styleTabBar(_ tabBar: UITabBar) {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = panel
        appearance.shadowColor = rule

        let itemAppearance = UITabBarItemAppearance()
        itemAppearance.normal.iconColor = muted
        itemAppearance.normal.titleTextAttributes = [
            .foregroundColor: muted,
            .font: UIFont.systemFont(ofSize: 11, weight: .medium)
        ]
        itemAppearance.selected.iconColor = ink
        itemAppearance.selected.titleTextAttributes = [
            .foregroundColor: ink,
            .font: UIFont.systemFont(ofSize: 11, weight: .bold)
        ]
        itemAppearance.normal.badgeBackgroundColor = statusBad
        itemAppearance.selected.badgeBackgroundColor = statusBad

        appearance.stackedLayoutAppearance = itemAppearance
        appearance.inlineLayoutAppearance = itemAppearance
        appearance.compactInlineLayoutAppearance = itemAppearance

        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = ink
        tabBar.unselectedItemTintColor = muted
    }
}

/// Flat square button following deyao-web-design (no rounded corners, ≥44pt height, instant press state).
final class SwissButton: UIButton {
    enum Style {
        case primary     // ink fill, onInk text
        case secondary   // panel fill, 1px rule border, ink text
        case danger      // statusBad fill, white text
        case dangerOutline // panel fill, 1px statusBad border, statusBad text
        case approve     // statusOk fill, white text
    }

    private let buttonStyle: Style

    init(title: String, style: Style = .primary) {
        self.buttonStyle = style
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setTitle(title, for: .normal)
        titleLabel?.font = Design.fontControl
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.85
        contentEdgeInsets = UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        layer.cornerRadius = 0
        heightAnchor.constraint(greaterThanOrEqualToConstant: Design.minTouch).isActive = true
        applyAppearance()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.72 : (isEnabled ? 1.0 : 0.45) }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1.0 : 0.45 }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyAppearance()
    }

    private func applyAppearance() {
        switch buttonStyle {
        case .primary:
            backgroundColor = Design.ink
            setTitleColor(Design.onInk, for: .normal)
            layer.borderWidth = 0
        case .secondary:
            backgroundColor = Design.panel
            setTitleColor(Design.ink, for: .normal)
            layer.borderWidth = Design.ruleWidth
            layer.borderColor = Design.rule.cgColor
        case .danger:
            backgroundColor = Design.statusBad
            setTitleColor(.white, for: .normal)
            layer.borderWidth = 0
        case .dangerOutline:
            backgroundColor = Design.panel
            setTitleColor(Design.statusBad, for: .normal)
            layer.borderWidth = Design.ruleWidth
            layer.borderColor = Design.statusBad.cgColor
        case .approve:
            backgroundColor = Design.statusOk
            setTitleColor(.white, for: .normal)
            layer.borderWidth = 0
        }
    }
}

/// Square bordered badge for status, operation, or scope flags.
final class SwissBadge: UILabel {
    private let insets = UIEdgeInsets(top: 3, left: 7, bottom: 3, right: 7)

    init(text: String, bg: UIColor, fg: UIColor, border: UIColor? = nil) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        self.text = text
        self.font = UIFont.monospacedSystemFont(ofSize: 11.5, weight: .bold)
        self.backgroundColor = bg
        self.textColor = fg
        self.layer.cornerRadius = 0
        if let border = border {
            self.layer.borderWidth = 1
            self.layer.borderColor = border.cgColor
        }
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right, height: s.height + insets.top + insets.bottom)
    }
}

/// Non-blocking bottom toast banner for copy / approve / deny confirmations.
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

            let banner = UIView()
            banner.translatesAutoresizingMaskIntoConstraints = false
            banner.isUserInteractionEnabled = false
            banner.backgroundColor = isError ? Design.statusBad : Design.ink
            banner.layer.cornerRadius = 0
            banner.accessibilityIdentifier = "toast-banner"

            let label = UILabel()
            label.translatesAutoresizingMaskIntoConstraints = false
            label.text = message
            label.font = Design.fontControl
            label.textColor = isError ? .white : Design.onInk
            label.numberOfLines = 2
            banner.addSubview(label)

            host.addSubview(banner)
            currentView = banner

            NSLayoutConstraint.activate([
                banner.leadingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.leadingAnchor, constant: 12),
                banner.trailingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.trailingAnchor, constant: -12),
                banner.bottomAnchor.constraint(equalTo: host.safeAreaLayoutGuide.bottomAnchor, constant: -60),
                label.topAnchor.constraint(equalTo: banner.topAnchor, constant: 12),
                label.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -12),
                label.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 14),
                label.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -14)
            ])

            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                if currentView === banner {
                    banner.removeFromSuperview()
                    currentView = nil
                }
            }
        }
    }
}
