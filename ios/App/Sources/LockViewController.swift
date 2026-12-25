import UIKit

final class LockViewController: UIViewController {
    private let onUnlock: () -> Void
    private let unlockButton = Design.makeButton(title: "Unlock with Face ID", systemImage: "faceid", style: .primary)
    private let signOutButton = Design.makeButton(title: "Sign Out", style: .secondary)
    private let statusLabel = UILabel()
    private var isPrompting = false

    init(onUnlock: @escaping () -> Void) {
        self.onUnlock = onUnlock
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Design.ground
        view.accessibilityIdentifier = "lock-screen"

        let card = Design.makeCard()
        view.addSubview(card)

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 12
        card.addSubview(stack)

        let iconWrap = UIStackView(arrangedSubviews: [Design.makeAppIconView(size: 72)])
        iconWrap.axis = .vertical
        iconWrap.alignment = .center

        let title = UILabel()
        title.text = "OpenBao Locked"
        title.font = Design.fontHeadline
        title.textColor = Design.ink
        title.textAlignment = .center

        let sub = UILabel()
        sub.text = SessionManager.shared.session?.displayName ?? "Authenticate to access secrets and approvals."
        sub.font = Design.fontBody
        sub.textColor = Design.muted
        sub.textAlignment = .center
        sub.numberOfLines = 0

        statusLabel.font = Design.fontLabel
        statusLabel.textColor = Design.statusBad
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true

        unlockButton.accessibilityIdentifier = "lock-unlock-button"
        unlockButton.addTarget(self, action: #selector(handleUnlockTap), for: .touchUpInside)

        signOutButton.accessibilityIdentifier = "lock-signout-button"
        signOutButton.addTarget(self, action: #selector(handleSignOutTap), for: .touchUpInside)

        stack.addArrangedSubview(iconWrap)
        stack.setCustomSpacing(16, after: iconWrap)
        stack.addArrangedSubview(title)
        stack.setCustomSpacing(4, after: title)
        stack.addArrangedSubview(sub)
        stack.setCustomSpacing(18, after: sub)
        stack.addArrangedSubview(statusLabel)
        stack.addArrangedSubview(unlockButton)
        stack.addArrangedSubview(signOutButton)

        NSLayoutConstraint.activate([
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            card.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 28),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24)
        ])
    }

    func triggerUnlock() {
        guard !isPrompting else { return }
        isPrompting = true
        statusLabel.isHidden = true
        Task { @MainActor in
            let ok = await SessionManager.shared.unlockWithBiometrics()
            self.isPrompting = false
            if ok {
                self.onUnlock()
            } else {
                self.statusLabel.text = "Authentication required to unlock."
                self.statusLabel.isHidden = false
            }
        }
    }

    @objc private func handleUnlockTap() {
        triggerUnlock()
    }

    @objc private func handleSignOutTap() {
        Task { @MainActor in
            await SessionManager.shared.signOut()
        }
    }
}
