import Foundation
import LocalAuthentication
import UIKit
import UserNotifications

extension Notification.Name {
    static let openBaoSessionChanged = Notification.Name("openBaoSessionChanged")
    static let openBaoTokenRenewed = Notification.Name("openBaoTokenRenewed")
    static let openBaoPendingCountChanged = Notification.Name("openBaoPendingCountChanged")
    static let openBaoOpenApproval = Notification.Name("openBaoOpenApproval")
    static let openBaoOpenWebPath = Notification.Name("openBaoOpenWebPath")
    static let openBaoAPNSStatusChanged = Notification.Name("openBaoAPNSStatusChanged")
}

/// Manages the authenticated OpenBao session, Keychain persistence, automatic token renewal,
/// Face ID / Touch ID lock state, and APNs device token registration.
@MainActor
final class SessionManager {
    static let shared = SessionManager()

    private(set) var session: StoredSession?
    private(set) var client: OpenBaoClient?
    private(set) var isLocked: Bool = false
    private(set) var lastBackgroundDate: Date?
    private(set) var apnsStatusText: String = "Not registered"
    private(set) var apnsServerEnabled: Bool = false
    private(set) var pendingApprovalCount: Int = 0

    private var renewTimer: Timer?
    private var pendingDeviceTokenHex: String?

    private init() {}

    func bootstrap() {
        let store = KeychainStore.shared
        // Launch flags for simulator UI testing
        if ProcessInfo.processInfo.arguments.contains("-reset") {
            store.clearSession()
        }
        if let testToken = store.launchArgValue("-test-token"), !testToken.isEmpty {
            let s = StoredSession(
                serverURL: store.serverURLString,
                token: testToken,
                authMethod: "oidc",
                displayName: "deyao@example.com",
                entityID: "entity-deyao",
                policies: ["admin", "default"],
                renewable: true,
                ttlSeconds: 3600,
                updatedAt: Date()
            )
            activateSession(s, persist: true, locked: false)
            return
        }

        if let stored = store.loadSession() {
            let needsLock = store.biometricLockEnabled
            activateSession(stored, persist: false, locked: needsLock)
        }
    }

    func activateSession(_ newSession: StoredSession, persist: Bool = true, locked: Bool = false) {
        self.session = newSession
        self.client = OpenBaoClient(baseURLString: newSession.serverURL, token: newSession.token)
        self.isLocked = locked
        if persist {
            KeychainStore.shared.serverURLString = newSession.serverURL
            KeychainStore.shared.saveSession(newSession)
        }
        startRenewTimer()
        NotificationCenter.default.post(name: .openBaoSessionChanged, object: self)

        Task {
            await refreshAndRenewIfNeeded(forceLookup: true)
            await syncAPNSDeviceIfPossible()
        }
    }

    func signOut() async {
        let activeClient = client
        if let tokenHex = pendingDeviceTokenHex ?? KeychainStore.shared.savedAPNSDeviceToken {
            try? await activeClient?.unregisterAPNSDevice(deviceToken: tokenHex)
        }
        stopRenewTimer()
        KeychainStore.shared.clearSession()
        session = nil
        client = nil
        isLocked = false
        pendingApprovalCount = 0
        await MainActor.run {
            try? UNUserNotificationCenter.current().setBadgeCount(0)
        }
        NotificationCenter.default.post(name: .openBaoPendingCountChanged, object: self)
        NotificationCenter.default.post(name: .openBaoSessionChanged, object: self)
    }

    func updatePendingCount(_ count: Int) {
        pendingApprovalCount = max(0, count)
        UNUserNotificationCenter.current().setBadgeCount(pendingApprovalCount) { _ in }
        NotificationCenter.default.post(name: .openBaoPendingCountChanged, object: self)
    }

    // MARK: - Biometric Lock Lifecycle

    func noteEnteredBackground() {
        lastBackgroundDate = Date()
    }

    func checkLockOnForeground() -> Bool {
        guard session != nil, KeychainStore.shared.biometricLockEnabled else {
            return false
        }
        guard !isLocked else { return true }
        let grace = KeychainStore.shared.lockGraceSeconds
        if let bg = lastBackgroundDate {
            if Date().timeIntervalSince(bg) >= TimeInterval(grace) {
                isLocked = true
                return true
            }
        }
        return false
    }

    func lockNow() {
        guard session != nil else { return }
        isLocked = true
    }

    func unlockWithBiometrics(reason: String = "Unlock OpenBao") async -> Bool {
        if ProcessInfo.processInfo.arguments.contains("-skip-biometrics") {
            isLocked = false
            return true
        }
        let ctx = LAContext()
        var error: NSError?
        let policy: LAPolicy = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
            ? .deviceOwnerAuthenticationWithBiometrics
            : .deviceOwnerAuthentication

        guard ctx.canEvaluatePolicy(policy, error: &error) else {
            // Simulator or device with no passcode enrolled
            isLocked = false
            return true
        }

        do {
            let ok = try await ctx.evaluatePolicy(policy, localizedReason: reason)
            if ok {
                isLocked = false
                lastBackgroundDate = nil
            }
            return ok
        } catch {
            // Fall back to device passcode if biometrics canceled/failed
            if policy == .deviceOwnerAuthenticationWithBiometrics {
                let fallbackCtx = LAContext()
                if fallbackCtx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) {
                    if let ok = try? await fallbackCtx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason), ok {
                        isLocked = false
                        lastBackgroundDate = nil
                        return true
                    }
                }
            }
            return false
        }
    }

    func confirmSensitiveAction(reason: String) async -> Bool {
        if ProcessInfo.processInfo.arguments.contains("-skip-biometrics") {
            return true
        }
        let ctx = LAContext()
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            return true
        }
        return (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    // MARK: - Automatic Token Renewal

    private func startRenewTimer() {
        stopRenewTimer()
        renewTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshAndRenewIfNeeded(forceLookup: false)
            }
        }
    }

    private func stopRenewTimer() {
        renewTimer?.invalidate()
        renewTimer = nil
    }

    func refreshAndRenewIfNeeded(forceLookup: Bool) async {
        guard var current = session, let activeClient = client else { return }
        do {
            if forceLookup {
                let info = try await activeClient.lookupSelf()
                current.displayName = info.displayName
                current.entityID = info.entityID
                current.policies = info.policies
                current.renewable = info.renewable
                current.ttlSeconds = info.ttl
                current.updatedAt = Date()
                session = current
                KeychainStore.shared.saveSession(current)
            }

            if current.shouldRenewNow || (forceLookup && current.renewable && current.ttlSeconds < 1800) {
                let renewed = try await activeClient.renewSelf()
                current.ttlSeconds = renewed.ttl
                current.renewable = renewed.renewable
                if !renewed.policies.isEmpty {
                    current.policies = renewed.policies
                }
                current.updatedAt = Date()
                session = current
                KeychainStore.shared.saveSession(current)
                NotificationCenter.default.post(name: .openBaoTokenRenewed, object: self)
            }
        } catch let err as OpenBaoError where err.isAuthFailure {
            await signOut()
        } catch {
            // Keep session on transient network failure; retry on next tick/foreground
        }
    }

    func renewTokenManually() async throws -> Int {
        guard var current = session, let activeClient = client else {
            throw OpenBaoError.unauthorized("No active session.")
        }
        let renewed = try await activeClient.renewSelf()
        current.ttlSeconds = renewed.ttl
        current.renewable = renewed.renewable
        if !renewed.policies.isEmpty {
            current.policies = renewed.policies
        }
        current.updatedAt = Date()
        session = current
        KeychainStore.shared.saveSession(current)
        NotificationCenter.default.post(name: .openBaoTokenRenewed, object: self)
        return renewed.ttl
    }

    // MARK: - APNs Push Registration

    func requestPushNotifications() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
            DispatchQueue.main.async {
                if granted {
                    self.apnsStatusText = "Requesting APNs token…"
                    UIApplication.shared.registerForRemoteNotifications()
                } else if let error = error {
                    self.apnsStatusText = "Push authorization error: \(error.localizedDescription)"
                } else {
                    self.apnsStatusText = "Notifications disabled in iOS Settings"
                }
                NotificationCenter.default.post(name: .openBaoAPNSStatusChanged, object: self)
            }
        }
    }

    func handleAPNSDeviceToken(_ tokenData: Data) {
        let hex = tokenData.map { String(format: "%02x", $0) }.joined()
        pendingDeviceTokenHex = hex
        KeychainStore.shared.savedAPNSDeviceToken = hex
        Task {
            await syncAPNSDeviceIfPossible()
        }
    }

    func handleAPNSRegistrationError(_ error: Error) {
        apnsStatusText = "APNs unavailable: \(error.localizedDescription)"
        NotificationCenter.default.post(name: .openBaoAPNSStatusChanged, object: self)
    }

    func syncAPNSDeviceIfPossible() async {
        guard let activeClient = client else { return }
        guard let tokenHex = pendingDeviceTokenHex ?? KeychainStore.shared.savedAPNSDeviceToken, !tokenHex.isEmpty else {
            if let status = try? await activeClient.fetchAPNSDeviceStatus() {
                apnsServerEnabled = status.apnsEnabled
                if apnsStatusText == "Not registered" {
                    apnsStatusText = status.apnsEnabled
                        ? "Waiting for iOS APNs device token"
                        : "Server APNs not configured"
                }
            }
            return
        }
        #if DEBUG
        let env = "sandbox"
        #else
        let env = "production"
        #endif
        let name = UIDevice.current.name
        do {
            let res = try await activeClient.registerAPNSDevice(deviceToken: tokenHex, environment: env, deviceName: name)
            apnsServerEnabled = res.apnsEnabled
            apnsStatusText = res.apnsEnabled
                ? "Registered (\(env)) · pushes active"
                : "Device registered · server APNs key pending"
        } catch {
            apnsStatusText = "Push registration failed: \(error.localizedDescription)"
        }
        NotificationCenter.default.post(name: .openBaoAPNSStatusChanged, object: self)
    }

    // MARK: - Clipboard Auto-Clearing Helper

    func copySecret(_ value: String, label: String = "Value") {
        let clearSec = KeychainStore.shared.clipboardClearSeconds
        let item: [String: Any] = [UIPasteboard.typeAutomatic: value]
        if clearSec > 0 {
            UIPasteboard.general.setItems(
                [item],
                options: [
                    .localOnly: true,
                    .expirationDate: Date().addingTimeInterval(TimeInterval(clearSec))
                ]
            )
            ToastBanner.show("\(label) copied · clears in \(clearSec)s")
        } else {
            UIPasteboard.general.setItems([item], options: [.localOnly: true])
            ToastBanner.show("\(label) copied (local only)")
        }
        let haptic = UIImpactFeedbackGenerator(style: .light)
        haptic.impactOccurred()
    }
}
