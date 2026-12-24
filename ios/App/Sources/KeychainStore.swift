import Foundation
import Security

/// Device-only Keychain wrapper (never backed up to iCloud) + user preference storage.
final class KeychainStore {
    static let shared = KeychainStore()

    private let service = "dev.de0ch.openbao.session"
    private let sessionAccount = "active_session_v1"
    private let defaults = UserDefaults.standard

    private enum PrefKey {
        static let serverURL = "openbao.serverURL"
        static let biometricLock = "openbao.biometricLockEnabled"
        static let lockGraceSeconds = "openbao.lockGraceSeconds"
        static let clipboardClearSeconds = "openbao.clipboardClearSeconds"
        static let apnsDeviceToken = "openbao.apnsDeviceToken"
    }

    static let defaultServerURL = "https://vault.deyaochen.com"

    var serverURLString: String {
        get {
            if let override = launchArgValue("-stub-url"), !override.isEmpty {
                return override
            }
            return defaults.string(forKey: PrefKey.serverURL) ?? Self.defaultServerURL
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            defaults.set(trimmed.isEmpty ? Self.defaultServerURL : trimmed, forKey: PrefKey.serverURL)
        }
    }

    var biometricLockEnabled: Bool {
        get {
            if ProcessInfo.processInfo.arguments.contains("-skip-biometrics") {
                return false
            }
            if defaults.object(forKey: PrefKey.biometricLock) == nil {
                return true
            }
            return defaults.bool(forKey: PrefKey.biometricLock)
        }
        set { defaults.set(newValue, forKey: PrefKey.biometricLock) }
    }

    /// Seconds in background before Face ID / Touch ID is required again (0 = immediately).
    var lockGraceSeconds: Int {
        get {
            if defaults.object(forKey: PrefKey.lockGraceSeconds) == nil {
                return 30
            }
            return defaults.integer(forKey: PrefKey.lockGraceSeconds)
        }
        set { defaults.set(newValue, forKey: PrefKey.lockGraceSeconds) }
    }

    /// Seconds before copied secret expires from local-only clipboard (0 = do not auto-clear).
    var clipboardClearSeconds: Int {
        get {
            if defaults.object(forKey: PrefKey.clipboardClearSeconds) == nil {
                return 60
            }
            return defaults.integer(forKey: PrefKey.clipboardClearSeconds)
        }
        set { defaults.set(newValue, forKey: PrefKey.clipboardClearSeconds) }
    }

    var savedAPNSDeviceToken: String? {
        get { defaults.string(forKey: PrefKey.apnsDeviceToken) }
        set { defaults.set(newValue, forKey: PrefKey.apnsDeviceToken) }
    }

    func saveSession(_ session: StoredSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sessionAccount
        ]
        SecItemDelete(query as CFDictionary)
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    func loadSession() -> StoredSession? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sessionAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    func clearSession() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: sessionAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    func launchArgValue(_ flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: flag), idx + 1 < args.count {
            return args[idx + 1]
        }
        return nil
    }
}
