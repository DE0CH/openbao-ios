import UIKit
import UserNotifications

@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let approvalCategoryID = "APPROVAL_REQUEST"
    static let approveActionID = "APPROVE_ACTION"
    static let denyActionID = "DENY_ACTION"

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        configureNotificationCategories()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }

    private func configureNotificationCategories() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let approveAction = UNNotificationAction(
            identifier: Self.approveActionID,
            title: "Approve",
            options: [.authenticationRequired]
        )
        let denyAction = UNNotificationAction(
            identifier: Self.denyActionID,
            title: "Deny",
            options: [.destructive, .authenticationRequired]
        )
        let category = UNNotificationCategory(
            identifier: Self.approvalCategoryID,
            actions: [approveAction, denyAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in
            SessionManager.shared.handleAPNSDeviceToken(deviceToken)
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in
            SessionManager.shared.handleAPNSRegistrationError(error)
        }
    }

    // Show banners even when app is in foreground, and refresh Approvals immediately.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let info = notification.request.content.userInfo
        if let openbao = info["openbao"] as? [String: Any],
           let accessor = openbao["accessor"] as? String {
            await MainActor.run {
                NotificationCenter.default.post(name: .openBaoOpenApproval, object: nil, userInfo: ["accessor": accessor, "refreshOnly": true])
            }
        }
        return [.banner, .sound, .badge]
    }

    // Handle tapping the notification or pressing Approve / Deny directly from the notification!
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let openbao = info["openbao"] as? [String: Any]
        let accessor = openbao?["accessor"] as? String ?? ""
        guard !accessor.isEmpty else { return }

        if response.actionIdentifier == Self.approveActionID {
            await handleQuickNotificationAction(accessor: accessor, approve: true)
            return
        }
        if response.actionIdentifier == Self.denyActionID {
            await handleQuickNotificationAction(accessor: accessor, approve: false)
            return
        }

        await MainActor.run {
            NotificationCenter.default.post(name: .openBaoOpenApproval, object: nil, userInfo: ["accessor": accessor])
        }
    }

    private func handleQuickNotificationAction(accessor: String, approve: Bool) async {
        guard let stored = KeychainStore.shared.loadSession() else { return }
        let client = OpenBaoClient(baseURLString: stored.serverURL, token: stored.token)
        do {
            if approve {
                _ = try await client.authorizeControlGroup(accessor: accessor)
            } else {
                try await client.denyControlGroup(accessor: accessor, reason: "Denied from iOS notification")
            }
            let remaining = (try? await client.listControlGroupRequests(status: "pending").count) ?? 0
            await MainActor.run {
                SessionManager.shared.updatePendingCount(remaining)
                NotificationCenter.default.post(name: .openBaoOpenApproval, object: nil, userInfo: ["accessor": accessor, "refreshOnly": true])
            }
        } catch {
            // If quick action fails (e.g. token expired), open the app on the Approvals card.
            await MainActor.run {
                NotificationCenter.default.post(name: .openBaoOpenApproval, object: nil, userInfo: ["accessor": accessor])
            }
        }
    }
}
