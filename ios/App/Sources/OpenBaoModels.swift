import CryptoKit
import Foundation

// MARK: - Session & Auth

struct StoredSession: Codable, Equatable {
    var serverURL: String
    var token: String
    var authMethod: String // "oidc" or "token"
    var displayName: String
    var entityID: String
    var policies: [String]
    var renewable: Bool
    var ttlSeconds: Int
    var updatedAt: Date

    var estimatedExpiry: Date? {
        guard ttlSeconds > 0 else { return nil }
        return updatedAt.addingTimeInterval(TimeInterval(ttlSeconds))
    }

    var remainingSeconds: Int {
        guard let exp = estimatedExpiry else { return 0 }
        return max(0, Int(exp.timeIntervalSinceNow))
    }

    var shouldRenewNow: Bool {
        guard renewable, ttlSeconds > 0 else { return false }
        let elapsed = Date().timeIntervalSince(updatedAt)
        return elapsed >= Double(ttlSeconds) * 0.45
    }
}

struct TokenLookupInfo: Equatable {
    let displayName: String
    let entityID: String
    let policies: [String]
    let renewable: Bool
    let ttl: Int
    let creationTTL: Int
    let expireTime: String?
}

struct ClusterHealth: Equatable {
    let initialized: Bool
    let sealed: Bool
    let standby: Bool
    let version: String
    let clusterName: String
}

// MARK: - Control Group Approvals

struct ApprovalEntityAlias: Equatable {
    let name: String
    let machine: String?
    let roleName: String?
}

struct ApprovalAuthorization: Equatable {
    let entityID: String
    let entityName: String
}

struct ApprovalDenial: Equatable {
    let timestamp: String
    let entityID: String
    let entityName: String
    let reason: String
}

struct GitHubScopeSummary: Equatable {
    let isPresetPath: Bool
    let repositories: String?
    let repositoryIDs: String?
    let permissions: String?
    let installation: String?
    var allReposWarning: Bool { !isPresetPath && repositories == nil && repositoryIDs == nil }
    var allPermsWarning: Bool { !isPresetPath && permissions == nil }
}

struct CloudflareScopeSummary: Equatable {
    let isPresetPath: Bool
    let permissions: String?
    let zones: String?
    let allZones: Bool
    let buckets: String?
    let ttl: String?
}

struct ApprovalRequest: Equatable {
    let accessor: String
    let status: String // "pending", "approved", "denied"
    let approved: Bool
    let denied: Bool
    let operation: String
    let path: String
    let reason: String
    let requesterLabel: String
    let creationTime: String
    let expireTime: String
    let expireDate: Date?
    let initialTTL: Int
    let authorizations: [ApprovalAuthorization]
    let denial: ApprovalDenial?
    let githubScope: GitHubScopeSummary?
    let cloudflareScope: CloudflareScopeSummary?

    var isPending: Bool { status == "pending" }
    var isApproved: Bool { status == "approved" }
    var isDenied: Bool { status == "denied" }
    var isEmergencyGithub: Bool { path.hasPrefix("github-emergency/") }
    var operationUpper: String { operation.isEmpty ? "REQUEST" : operation.uppercased() }

    func currentTTLSeconds(now: Date = Date()) -> Int {
        if let exp = expireDate {
            return max(0, Int(exp.timeIntervalSince(now)))
        }
        return max(0, initialTTL)
    }

    static func formatTTL(_ seconds: Int) -> String {
        if seconds <= 0 { return "Expired" }
        let mins = seconds / 60
        let secs = seconds % 60
        if mins >= 60 {
            return "\(mins / 60)h \(mins % 60)m"
        }
        if mins > 0 {
            return "\(mins)m \(secs)s"
        }
        return "\(secs)s"
    }
}

// MARK: - KV v2 Secrets

struct SecretMount: Equatable {
    let path: String        // without trailing slash, e.g. "secret"
    let type: String        // "kv"
    let version: String     // "2" or "1"
    let description: String
}

struct SecretItem: Equatable {
    let mount: String
    let fullPath: String    // e.g. "sensitive/infra/aws" or "sensitive/infra/"
    let name: String        // e.g. "aws" or "infra/"
    let isFolder: Bool
    var descriptionText: String?
    var keyDescriptions: [String: String] = [:]
}

struct SecretVersionMeta: Equatable {
    let version: Int
    let createdTime: String
    let deletionTime: String
    let destroyed: Bool
}

struct SecretMetadata: Equatable {
    let currentVersion: Int
    let createdTime: String
    let updatedTime: String
    let customMetadata: [String: String]
    let versions: [SecretVersionMeta]

    var entryDescription: String? {
        let d = customMetadata["_description"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (d?.isEmpty == false) ? d : nil
    }
}

struct SecretDetail: Equatable {
    let mount: String
    let path: String
    let version: Int
    let data: [String: String]
    let metadata: SecretMetadata
    let sortedKeys: [String]
}

struct RegisteredDevice: Equatable {
    let id: String
    let name: String
    let environment: String
    let updatedAt: String
}

struct DeviceRegistryStatus: Equatable {
    let apnsEnabled: Bool
    let deviceCount: Int
    let devices: [RegisteredDevice]
}

// MARK: - RFC 6238 TOTP Generator (Pure CryptoKit)

struct TOTPConfig: Equatable {
    let secret: Data
    let digits: Int
    let period: Int
    let algorithm: String // SHA1, SHA256, SHA512
    let label: String?

    /// Parses either an `otpauth://totp/...` URI or a bare Base32 secret when key name indicates TOTP.
    static func parse(keyName: String, value: String) -> TOTPConfig? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("otpauth://totp/") {
            guard let comps = URLComponents(string: trimmed),
                  let secretStr = comps.queryItems?.first(where: { $0.name.lowercased() == "secret" })?.value,
                  let secretData = base32Decode(secretStr) else {
                return nil
            }
            let digits = Int(comps.queryItems?.first(where: { $0.name.lowercased() == "digits" })?.value ?? "") ?? 6
            let period = Int(comps.queryItems?.first(where: { $0.name.lowercased() == "period" })?.value ?? "") ?? 30
            let algo = (comps.queryItems?.first(where: { $0.name.lowercased() == "algorithm" })?.value ?? "SHA1").uppercased()
            let label = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return TOTPConfig(secret: secretData, digits: max(6, min(8, digits)), period: max(15, period), algorithm: algo, label: label.isEmpty ? nil : label)
        }
        let upperKey = keyName.uppercased()
        if (upperKey.contains("TOTP") || upperKey.contains("OTP_SECRET") || upperKey.hasSuffix("_2FA")) && trimmed.count >= 16 {
            if let data = base32Decode(trimmed) {
                return TOTPConfig(secret: data, digits: 6, period: 30, algorithm: "SHA1", label: nil)
            }
        }
        return nil
    }

    func generateCode(at date: Date = Date()) -> (code: String, secondsRemaining: Int, progress: Float) {
        let epoch = Int64(date.timeIntervalSince1970)
        let counter = UInt64(epoch / Int64(period))
        let elapsed = Int(epoch % Int64(period))
        let remaining = period - elapsed

        var bigEndianCounter = counter.bigEndian
        let counterData = Data(bytes: &bigEndianCounter, count: MemoryLayout<UInt64>.size)
        let symKey = SymmetricKey(data: secret)

        let hashBytes: [UInt8]
        switch algorithm {
        case "SHA256":
            hashBytes = Array(HMAC<SHA256>.authenticationCode(for: counterData, using: symKey))
        case "SHA512":
            hashBytes = Array(HMAC<SHA512>.authenticationCode(for: counterData, using: symKey))
        default:
            hashBytes = Array(HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: symKey))
        }

        let offset = Int(hashBytes[hashBytes.count - 1] & 0x0F)
        let truncated =
            (UInt32(hashBytes[offset] & 0x7F) << 24)
            | (UInt32(hashBytes[offset + 1]) << 16)
            | (UInt32(hashBytes[offset + 2]) << 8)
            | UInt32(hashBytes[offset + 3])

        let mod: UInt32 = digits == 8 ? 100_000_000 : (digits == 7 ? 10_000_000 : 1_000_000)
        let otp = truncated % mod
        let raw = String(format: "%0\(digits)u", otp)
        return (raw, remaining, Float(remaining) / Float(period))
    }

    static func base32Decode(_ input: String) -> Data? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
        var lookup = [Character: UInt8]()
        for (i, c) in alphabet.enumerated() { lookup[c] = UInt8(i) }

        let cleaned = input.uppercased().filter { $0 != " " && $0 != "-" && $0 != "=" }
        guard !cleaned.isEmpty else { return nil }
        var bytes = [UInt8]()
        var buffer: UInt32 = 0
        var bitsLeft = 0
        for ch in cleaned {
            guard let val = lookup[ch] else { return nil }
            buffer = (buffer << 5) | UInt32(val)
            bitsLeft += 5
            if bitsLeft >= 8 {
                bitsLeft -= 8
                bytes.append(UInt8((buffer >> bitsLeft) & 0xFF))
            }
        }
        return bytes.isEmpty ? nil : Data(bytes)
    }
}
