import UIKit

final class MainTabBarController: UITabBarController {
    private let approvalsVC = ApprovalsViewController()
    private let secretsVC = SecretsViewController()
    private let webVC = WebVaultViewController()
    private let settingsVC = SettingsViewController()

    private var approvalsNav: UINavigationController!
    private var secretsNav: UINavigationController!
    private var webNav: UINavigationController!
    private var settingsNav: UINavigationController!

    override func viewDidLoad() {
        super.viewDidLoad()
        Design.styleTabBar(tabBar)

        approvalsNav = wrap(
            approvalsVC,
            title: "Approvals",
            image: "checkmark.shield",
            selectedImage: "checkmark.shield.fill",
            tag: 0,
            id: "tab-approvals",
            largeTitles: true
        )
        secretsNav = wrap(
            secretsVC,
            title: "Secrets",
            image: "key",
            selectedImage: "key.fill",
            tag: 1,
            id: "tab-secrets",
            largeTitles: true
        )
        webNav = wrap(
            webVC,
            title: "Web UI",
            image: "globe",
            selectedImage: "globe",
            tag: 2,
            id: "tab-web",
            largeTitles: false
        )
        settingsNav = wrap(
            settingsVC,
            title: "Settings",
            image: "gearshape",
            selectedImage: "gearshape.fill",
            tag: 3,
            id: "tab-settings",
            largeTitles: true
        )

        viewControllers = [approvalsNav, secretsNav, webNav, settingsNav]
        selectedIndex = 0

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePendingCountChanged),
            name: .openBaoPendingCountChanged,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOpenApproval(_:)),
            name: .openBaoOpenApproval,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleOpenWebPath(_:)),
            name: .openBaoOpenWebPath,
            object: nil
        )

        handlePendingCountChanged()
    }

    private func wrap(
        _ vc: UIViewController,
        title: String,
        image: String,
        selectedImage: String,
        tag: Int,
        id: String,
        largeTitles: Bool
    ) -> UINavigationController {
        let nav = UINavigationController(rootViewController: vc)
        Design.styleNavBar(nav.navigationBar, prefersLargeTitles: largeTitles)
        let item = UITabBarItem(
            title: title,
            image: UIImage(systemName: image),
            selectedImage: UIImage(systemName: selectedImage)
        )
        item.tag = tag
        item.accessibilityIdentifier = id
        nav.tabBarItem = item
        return nav
    }

    @objc private func handlePendingCountChanged() {
        let count = SessionManager.shared.pendingApprovalCount
        approvalsNav.tabBarItem.badgeValue = count > 0 ? "\(count)" : nil
    }

    @objc private func handleOpenApproval(_ note: Notification) {
        let accessor = note.userInfo?["accessor"] as? String
        let refreshOnly = note.userInfo?["refreshOnly"] as? Bool ?? false
        if !refreshOnly {
            selectedIndex = 0
            approvalsNav.popToRootViewController(animated: false)
        }
        approvalsVC.refreshAndHighlight(accessor: accessor)
    }

    @objc private func handleOpenWebPath(_ note: Notification) {
        guard let fragment = note.userInfo?["path"] as? String else { return }
        selectedIndex = 2
        webNav.popToRootViewController(animated: false)
        webVC.navigate(toUIPath: fragment)
    }
}
