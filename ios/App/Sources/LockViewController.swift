import UIKit

final class LockViewController: UIViewController {
    private let onUnlock: () -> Void
    private let unlockButton = SwissButton(title: "Unlock with Face ID", style: .primary)
    private let signOutButton = SwissButton(title: "Sign Out", style: .secondary)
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

        let sheet = UIView()
        sheet.translatesAutoresizingMaskIntoConstraints = false
        sheet.backgroundColor = Design.panel
        sheet.layer.borderWidth = Design.ruleWidth
        sheet.layer.borderColor = Design.rule.cgColor
        view.addSubview(sheet)

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 14
        sheet.addSubview(stack)

        let title = UILabel()
        title.text = "OpenBao Locked"
        title.font = Design.fontHeadline
        title.textColor = Design.ink

        let sub = UILabel()
        sub.text = SessionManager.shared.session?.displayName ?? "Authenticate to access secrets and approvals."
        sub.font = Design.fontBody
        sub.textColor = Design.muted
        sub.numberOfLines = 0

        statusLabel.font = Design.fontLabel
        statusLabel.textColor = Design.statusBad
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true

        unlockButton.accessibilityIdentifier = "lock-unlock-button"
        unlockButton.addTarget(self, action: #selector(handleUnlockTap), for: .touchUpInside)

        signOutButton.accessibilityIdentifier = "lock-signout-button"
        signOutButton.addTarget(self, action: #selector(handleSignOutTap), for: .touchUpInside)

        stack.addArrangedSubview(title)
        stack.addArrangedSubview(sub)
        stack.addArrangedSubview(statusLabel)
        stack.addArrangedSubview(unlockButton)
        stack.addArrangedSubview(signOutButton)

        NSLayoutConstraint.activate([
            sheet.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            sheet.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            sheet.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: sheet.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: sheet.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: sheet.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: sheet.bottomAnchor, constant: -20)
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
