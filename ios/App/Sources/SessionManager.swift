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
    private var pushTask: Task<Void, Never>?
    private let retryDelays = [2, 8, 30]
    private var registrationFailures = 0
    private var signingOut = false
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
        pushTask?.cancel()
        pendingDeviceTokenHex = nil
        apnsStatusText = "Not registered"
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
        }
        requestPushNotifications()
    }

    func signOut() async {
        guard !signingOut else { return }
        signingOut = true
        defer { signingOut = false }
        pushTask?.cancel()
        let activeClient = client
        if let tokenHex = pendingDeviceTokenHex ?? KeychainStore.shared.savedAPNSDeviceToken {
            try? await activeClient?.unregisterAPNSDevice(deviceToken: tokenHex)
        }
        pendingDeviceTokenHex = nil
        KeychainStore.shared.savedAPNSDeviceToken = nil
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
                guard activeClient === client, !signingOut else { return }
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
                guard activeClient === client, !signingOut else { return }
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
            guard activeClient === client else { return }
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

    private func setPushStatus(_ text: String) {
        apnsStatusText = text
        NotificationCenter.default.post(name: .openBaoAPNSStatusChanged, object: self)
    }

    func requestPushNotifications() {
        guard client != nil, !signingOut else { return }
        if ProcessInfo.processInfo.arguments.contains("-skip-biometrics") {
            #if targetEnvironment(simulator)
            if KeychainStore.shared.launchArgValue("-simulate-push") == "yes",
               client?.baseURLString == "http://127.0.0.1:8765/flaky" {
                handleAPNSDeviceToken(Data(repeating: 1, count: 32))
            }
            #endif
            return
        }
        pushTask?.cancel()
        registrationFailures = 0
        pushTask = Task {
            do {
                let granted = try await UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.alert, .badge, .sound])
                guard !Task.isCancelled else { return }
                guard granted else {
                    setPushStatus("Notifications disabled in iOS Settings")
                    return
                }
                setPushStatus("Requesting APNs token…")
                UIApplication.shared.registerForRemoteNotifications()
            } catch {
                guard !Task.isCancelled else { return }
                setPushStatus("Push authorization error: \(error.localizedDescription)")
            }
        }
    }

    func handleAPNSRegistrationError(_ error: Error) {
        guard client != nil, !signingOut else { return }
        pushTask?.cancel()
        guard registrationFailures < retryDelays.count else {
            setPushStatus("APNs unavailable: \(error.localizedDescription)")
            return
        }
        let delay = retryDelays[registrationFailures]
        registrationFailures += 1
        setPushStatus("APNs unavailable · retrying in \(delay)s")
        pushTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    func handleAPNSDeviceToken(_ tokenData: Data) {
        guard let activeClient = client, !signingOut, !tokenData.isEmpty else { return }
        pushTask?.cancel()
        registrationFailures = 0
        let hex = tokenData.map { String(format: "%02x", $0) }.joined()
        pendingDeviceTokenHex = hex
        // Only use the persisted token for cleanup on sign-out. APNs can rotate it.
        KeychainStore.shared.savedAPNSDeviceToken = hex
        #if DEBUG
        let env = "sandbox"
        #else
        let env = "production"
        #endif
        pushTask = Task {
            for (attempt, delay) in ([0] + retryDelays).enumerated() {
                if delay > 0 {
                    setPushStatus("Registration failed · retrying in \(delay)s")
                    try? await Task.sleep(for: .seconds(delay))
                }
                guard !Task.isCancelled else { return }
                setPushStatus("Registering with OpenBao…")
                do {
                    let result = try await activeClient.registerAPNSDevice(
                        deviceToken: hex, environment: env, deviceName: UIDevice.current.name
                    )
                    guard !Task.isCancelled else { return }
                    guard result.registered else {
                        setPushStatus("OpenBao did not confirm registration")
                        return
                    }
                    setPushStatus(result.apnsEnabled
                        ? "Registered (\(env)) · pushes active"
                        : "Device registered · server APNs key pending")
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    if attempt < retryDelays.count, let failure = error as? OpenBaoError {
                        switch failure {
                        case .networkError, .apiError(408, _), .apiError(429, _), .apiError(500...599, _):
                            continue
                        default: break
                        }
                    }
                    setPushStatus("Push registration failed: \(error.localizedDescription)")
                    return
                }
            }
        }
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
