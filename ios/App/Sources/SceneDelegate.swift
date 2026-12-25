import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var privacyShield: UIView?
    private var lockOverlay: LockViewController?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: windowScene)
        win.backgroundColor = Design.ground
        self.window = win

        SessionManager.shared.bootstrap()
        installRootController(animated: false)
        win.makeKeyAndVisible()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionChanged),
            name: .openBaoSessionChanged,
            object: nil
        )

        if SessionManager.shared.session != nil && !ProcessInfo.processInfo.arguments.contains("-skip-biometrics") {
            SessionManager.shared.requestPushNotifications()
        }

        if SessionManager.shared.isLocked {
            presentLockScreen()
        }
    }

    @objc private func sessionChanged() {
        installRootController(animated: false)
        if SessionManager.shared.session != nil && !ProcessInfo.processInfo.arguments.contains("-skip-biometrics") {
            SessionManager.shared.requestPushNotifications()
        }
    }

    private func installRootController(animated: Bool) {
        guard let win = window else { return }
        if SessionManager.shared.session != nil {
            if !(win.rootViewController is MainTabBarController) {
                win.rootViewController = MainTabBarController()
            }
        } else {
            dismissLockScreen()
            if !(win.rootViewController is SignInViewController) {
                win.rootViewController = SignInViewController()
            }
        }
    }

    func sceneWillResignActive(_ scene: UIScene) {
        showPrivacyShield()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        SessionManager.shared.noteEnteredBackground()
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        hidePrivacyShield()
        if SessionManager.shared.checkLockOnForeground() {
            presentLockScreen()
        } else if SessionManager.shared.session != nil {
            Task { @MainActor in
                await SessionManager.shared.refreshAndRenewIfNeeded(forceLookup: false)
            }
        }
    }

    private func showPrivacyShield() {
        guard let win = window, SessionManager.shared.session != nil, privacyShield == nil else { return }
        let shield = UIView(frame: win.bounds)
        shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shield.backgroundColor = Design.ground

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14

        let icon = Design.makeAppIconView(size: 72)
        let title = UILabel()
        title.text = "OpenBao"
        title.font = Design.fontHeadline
        title.textColor = Design.ink

        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(title)
        shield.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: shield.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: shield.centerYAnchor)
        ])

        win.addSubview(shield)
        privacyShield = shield
    }

    private func hidePrivacyShield() {
        privacyShield?.removeFromSuperview()
        privacyShield = nil
    }

    func presentLockScreen() {
        guard let win = window, lockOverlay == nil else { return }
        let vc = LockViewController { [weak self] in
            self?.dismissLockScreen()
        }
        vc.view.frame = win.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        win.addSubview(vc.view)
        lockOverlay = vc
        vc.triggerUnlock()
    }

    private func dismissLockScreen() {
        lockOverlay?.view.removeFromSuperview()
        lockOverlay = nil
    }
}
