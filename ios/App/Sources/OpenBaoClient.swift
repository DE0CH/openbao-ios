import Foundation

enum OpenBaoError: LocalizedError, Equatable {
    case invalidURL
    case unauthorized(String)
    case apiError(Int, String)
    case decodingError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid OpenBao server URL."
        case .unauthorized(let msg):
            return msg.isEmpty ? "Session expired or unauthorized. Please sign in again." : msg
        case .apiError(let code, let msg):
            return msg.isEmpty ? "OpenBao returned HTTP \(code)." : msg
        case .decodingError(let msg):
            return "Unexpected OpenBao response: \(msg)"
        case .networkError(let msg):
            return msg
        }
    }

    var isAuthFailure: Bool {
        if case .unauthorized = self { return true }
        return false
    }
}

/// Async/await OpenBao HTTP `/v1/*` REST API client.
final class OpenBaoClient {
    let baseURLString: String
    var token: String?
    private let session: URLSession

    init(baseURLString: String, token: String? = nil) {
        self.baseURLString = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.token = token
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 35
        cfg.httpAdditionalHeaders = [
            "User-Agent": "openbao-ios/1.0"
        ]
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - Low-level HTTP

    private func makeURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var comps = URLComponents(string: baseURLString + cleanPath) else {
            throw OpenBaoError.invalidURL
        }
        if !queryItems.isEmpty {
            comps.queryItems = queryItems
        }
        guard let url = comps.url else {
            throw OpenBaoError.invalidURL
        }
        return url
    }

    private func requestJSON(
        method: String,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: [String: Any]? = nil,
        contentType: String = "application/json",
        authenticated: Bool = true
    ) async throws -> [String: Any] {
        let url = try makeURL(path: path, queryItems: queryItems)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("openbao-ios/1.0", forHTTPHeaderField: "User-Agent")

        if authenticated, let token = token, !token.isEmpty {
            req.setValue(token, forHTTPHeaderField: "X-Vault-Token")
        }
        if let body = body {
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw OpenBaoError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw OpenBaoError.networkError("Invalid HTTP response.")
        }

        let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let errMessages = (parsed["errors"] as? [String])?.joined(separator: "; ") ?? ""

        if http.statusCode == 403 || http.statusCode == 401 {
            // Distinguish expired/invalid token vs permission denied on a specific path
            if path.contains("auth/token/lookup-self") || errMessages.lowercased().contains("bad token") || errMessages.lowercased().contains("invalid token") {
                throw OpenBaoError.unauthorized(errMessages)
            }
            throw OpenBaoError.apiError(http.statusCode, errMessages.isEmpty ? "Permission denied." : errMessages)
        }

        if http.statusCode == 204 || data.isEmpty {
            return [:]
        }

        guard (200..<300).contains(http.statusCode) else {
            throw OpenBaoError.apiError(http.statusCode, errMessages)
        }

        return parsed
    }

    // MARK: - Auth (OIDC + Token)

    func fetchOIDCAuthURL(role: String = "", mount: String = "oidc", clientNonce: String) async throws -> URL {
        let redirectURI = "\(baseURLString)/ui/vault/auth/\(mount)/oidc/callback"
        let json = try await requestJSON(
            method: "POST",
            path: "/v1/auth/\(mount)/oidc/auth_url",
            body: [
                "role": role,
                "redirect_uri": redirectURI,
                "client_nonce": clientNonce
            ],
            authenticated: false
        )
        guard let data = json["data"] as? [String: Any],
              let authURLStr = data["auth_url"] as? String,
              let url = URL(string: authURLStr) else {
            throw OpenBaoError.decodingError("Missing auth_url in OIDC response.")
        }
        return url
    }

    func completeOIDCCallback(mount: String = "oidc", state: String, code: String, clientNonce: String) async throws -> StoredSession {
        var items = [
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code", value: code)
        ]
        if !clientNonce.isEmpty {
            items.append(URLQueryItem(name: "client_nonce", value: clientNonce))
        }
        let json = try await requestJSON(
            method: "GET",
            path: "/v1/auth/\(mount)/oidc/callback",
            queryItems: items,
            authenticated: false
        )
        guard let auth = json["auth"] as? [String: Any],
              let clientToken = auth["client_token"] as? String, !clientToken.isEmpty else {
            throw OpenBaoError.decodingError("Missing auth.client_token from OIDC callback.")
        }
        let policies = auth["policies"] as? [String] ?? []
        let entityID = auth["entity_id"] as? String ?? ""
        let renewable = auth["renewable"] as? Bool ?? false
        let leaseDuration = auth["lease_duration"] as? Int ?? 0
        let metadata = auth["metadata"] as? [String: Any] ?? [:]
        let displayName = (metadata["email"] as? String)
            ?? (metadata["name"] as? String)
            ?? (auth["display_name"] as? String)
            ?? "oidc"

        return StoredSession(
            serverURL: baseURLString,
            token: clientToken,
            authMethod: "oidc",
            displayName: displayName,
            entityID: entityID,
            policies: policies,
            renewable: renewable,
            ttlSeconds: leaseDuration,
            updatedAt: Date()
        )
    }

    func lookupSelf() async throws -> TokenLookupInfo {
        let json = try await requestJSON(method: "GET", path: "/v1/auth/token/lookup-self")
        guard let data = json["data"] as? [String: Any] else {
            throw OpenBaoError.decodingError("Missing data in token lookup-self.")
        }
        return TokenLookupInfo(
            displayName: data["display_name"] as? String ?? "token",
            entityID: data["entity_id"] as? String ?? "",
            policies: data["policies"] as? [String] ?? [],
            renewable: data["renewable"] as? Bool ?? false,
            ttl: data["ttl"] as? Int ?? 0,
            creationTTL: data["creation_ttl"] as? Int ?? 0,
            expireTime: data["expire_time"] as? String
        )
    }

    func renewSelf() async throws -> (ttl: Int, renewable: Bool, policies: [String]) {
        let json = try await requestJSON(method: "POST", path: "/v1/auth/token/renew-self", body: [:])
        guard let auth = json["auth"] as? [String: Any] else {
            throw OpenBaoError.decodingError("Missing auth in renew-self response.")
        }
        let ttl = auth["lease_duration"] as? Int ?? 0
        let renewable = auth["renewable"] as? Bool ?? false
        let policies = auth["policies"] as? [String] ?? []
        return (ttl, renewable, policies)
    }

    // MARK: - Cluster Health

    func fetchHealth() async throws -> ClusterHealth {
        let url = try makeURL(
            path: "/v1/sys/health",
            queryItems: [
                URLQueryItem(name: "standbycode", value: "200"),
                URLQueryItem(name: "sealedcode", value: "200"),
                URLQueryItem(name: "uninitcode", value: "200")
            ]
        )
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("openbao-ios/1.0", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await session.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return ClusterHealth(
            initialized: json["initialized"] as? Bool ?? false,
            sealed: json["sealed"] as? Bool ?? true,
            standby: json["standby"] as? Bool ?? false,
            version: json["version"] as? String ?? "unknown",
            clusterName: json["cluster_name"] as? String ?? "openbao"
        )
    }

    // MARK: - Control Group Approvals & APNs Devices

    func listControlGroupRequests(status: String = "all") async throws -> [ApprovalRequest] {
        let json = try await requestJSON(
            method: "GET",
            path: "/v1/sys/control-group/requests",
            queryItems: [URLQueryItem(name: "status", value: status)]
        )
        let data = json["data"] as? [String: Any] ?? [:]
        let rawList = data["requests"] as? [[String: Any]] ?? []
        return rawList.map(Self.parseApprovalRequest)
    }

    func authorizeControlGroup(accessor: String) async throws -> Bool {
        let json = try await requestJSON(
            method: "POST",
            path: "/v1/sys/control-group/authorize",
            body: ["accessor": accessor]
        )
        let data = json["data"] as? [String: Any] ?? [:]
        return data["approved"] as? Bool ?? false
    }

    func denyControlGroup(accessor: String, reason: String) async throws {
        _ = try await requestJSON(
            method: "POST",
            path: "/v1/sys/control-group/deny",
            body: [
                "accessor": accessor,
                "reason": reason.trimmingCharacters(in: .whitespacesAndNewlines)
            ]
        )
    }

    func registerAPNSDevice(deviceToken: String, environment: String, deviceName: String) async throws -> (registered: Bool, apnsEnabled: Bool) {
        let json = try await requestJSON(
            method: "POST",
            path: "/v1/sys/control-group/devices",
            body: [
                "device_token": deviceToken,
                "environment": environment,
                "device_name": deviceName
            ]
        )
        let data = json["data"] as? [String: Any] ?? [:]
        return (data["registered"] as? Bool ?? false, data["apns_enabled"] as? Bool ?? false)
    }

    func unregisterAPNSDevice(deviceToken: String) async throws {
        _ = try await requestJSON(
            method: "DELETE",
            path: "/v1/sys/control-group/devices",
            body: ["device_token": deviceToken]
        )
    }

    func fetchAPNSDeviceStatus() async throws -> DeviceRegistryStatus {
        let json = try await requestJSON(method: "GET", path: "/v1/sys/control-group/devices")
        let data = json["data"] as? [String: Any] ?? [:]
        let enabled = data["apns_enabled"] as? Bool ?? false
        let rawDevices = data["devices"] as? [[String: Any]] ?? []
        let parsed = rawDevices.map { d in
            RegisteredDevice(
                id: d["device_id"] as? String ?? "",
                name: d["device_name"] as? String ?? "iPhone",
                environment: d["environment"] as? String ?? "production",
                updatedAt: d["updated_at"] as? String ?? ""
            )
        }
        return DeviceRegistryStatus(apnsEnabled: enabled, deviceCount: parsed.count, devices: parsed)
    }

    // MARK: - KV v2 Secrets

    func listKVMounts() async throws -> [SecretMount] {
        let json = try await requestJSON(method: "GET", path: "/v1/sys/mounts")
        let root = (json["data"] as? [String: Any]) ?? json
        var mounts: [SecretMount] = []
        for (rawKey, rawVal) in root {
            guard let info = rawVal as? [String: Any],
                  let type = info["type"] as? String,
                  type == "kv" else { continue }
            let options = info["options"] as? [String: Any] ?? [:]
            let version = (options["version"] as? String) ?? "1"
            let desc = info["description"] as? String ?? ""
            let path = rawKey.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !path.isEmpty {
                mounts.append(SecretMount(path: path, type: type, version: version, description: desc))
            }
        }
        mounts.sort { a, b in
            if a.path == "secret" { return true }
            if b.path == "secret" { return false }
            return a.path < b.path
        }
        if mounts.isEmpty {
            mounts.append(SecretMount(path: "secret", type: "kv", version: "2", description: "KV v2"))
        }
        return mounts
    }

    func listKVKeys(mount: String, prefix: String) async throws -> [SecretItem] {
        let cleanPrefix = prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = cleanPrefix.isEmpty
            ? "/v1/\(mount)/metadata"
            : "/v1/\(mount)/metadata/\(Self.encodePath(cleanPrefix))"
        do {
            let json = try await requestJSON(
                method: "GET",
                path: path,
                queryItems: [URLQueryItem(name: "list", value: "true")]
            )
            let data = json["data"] as? [String: Any] ?? [:]
            let keys = data["keys"] as? [String] ?? []
            return keys.sorted { a, b in
                let aDir = a.hasSuffix("/")
                let bDir = b.hasSuffix("/")
                if aDir != bDir { return aDir }
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }.map { key in
                let isDir = key.hasSuffix("/")
                let full = cleanPrefix.isEmpty ? key : "\(cleanPrefix)/\(key)"
                return SecretItem(mount: mount, fullPath: full, name: key, isFolder: isDir)
            }
        } catch let err as OpenBaoError {
            if case .apiError(404, _) = err {
                return []
            }
            throw err
        }
    }

    func fetchKVMetadata(mount: String, path: String) async throws -> SecretMetadata {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let json = try await requestJSON(method: "GET", path: "/v1/\(mount)/metadata/\(Self.encodePath(clean))")
        let data = json["data"] as? [String: Any] ?? [:]
        let currentVersion = data["current_version"] as? Int ?? 1
        let created = data["created_time"] as? String ?? ""
        let updated = data["updated_time"] as? String ?? ""
        var customMeta: [String: String] = [:]
        if let rawCustom = data["custom_metadata"] as? [String: Any] {
            for (k, v) in rawCustom {
                customMeta[k] = String(describing: v)
            }
        }
        var versions: [SecretVersionMeta] = []
        if let rawVersions = data["versions"] as? [String: Any] {
            for (verStr, rawInfo) in rawVersions {
                guard let ver = Int(verStr), let info = rawInfo as? [String: Any] else { continue }
                versions.append(SecretVersionMeta(
                    version: ver,
                    createdTime: info["created_time"] as? String ?? "",
                    deletionTime: info["deletion_time"] as? String ?? "",
                    destroyed: info["destroyed"] as? Bool ?? false
                ))
            }
            versions.sort { $0.version > $1.version }
        }
        return SecretMetadata(
            currentVersion: currentVersion,
            createdTime: created,
            updatedTime: updated,
            customMetadata: customMeta,
            versions: versions
        )
    }

    func fetchKVSecret(mount: String, path: String, version: Int? = nil) async throws -> SecretDetail {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var query: [URLQueryItem] = []
        if let version = version {
            query.append(URLQueryItem(name: "version", value: "\(version)"))
        }

        async let dataJSONTask = requestJSON(method: "GET", path: "/v1/\(mount)/data/\(Self.encodePath(clean))", queryItems: query)
        async let metaTask = fetchKVMetadata(mount: mount, path: clean)

        let dataJSON = try await dataJSONTask
        let metadata = (try? await metaTask) ?? SecretMetadata(currentVersion: version ?? 1, createdTime: "", updatedTime: "", customMetadata: [:], versions: [])

        let outerData = dataJSON["data"] as? [String: Any] ?? [:]
        let rawMap = outerData["data"] as? [String: Any] ?? [:]
        let respMeta = outerData["metadata"] as? [String: Any] ?? [:]
        let resolvedVersion = respMeta["version"] as? Int ?? version ?? metadata.currentVersion

        var kv: [String: String] = [:]
        for (k, v) in rawMap {
            if let s = v as? String {
                kv[k] = s
            } else if v is NSNull {
                kv[k] = ""
            } else if let encoded = try? JSONSerialization.data(withJSONObject: v, options: [.fragmentsAllowed]),
                      let str = String(data: encoded, encoding: .utf8) {
                kv[k] = str
            } else {
                kv[k] = String(describing: v)
            }
        }

        return SecretDetail(
            mount: mount,
            path: clean,
            version: resolvedVersion,
            data: kv,
            metadata: metadata,
            sortedKeys: kv.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        )
    }

    func writeKVSecret(mount: String, path: String, data: [String: String], customMetadata: [String: String]?) async throws {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        _ = try await requestJSON(
            method: "POST",
            path: "/v1/\(mount)/data/\(Self.encodePath(clean))",
            body: ["data": data]
        )
        if let customMetadata = customMetadata, !customMetadata.isEmpty {
            _ = try await requestJSON(
                method: "PATCH",
                path: "/v1/\(mount)/metadata/\(Self.encodePath(clean))",
                body: ["custom_metadata": customMetadata],
                contentType: "application/merge-patch+json"
            )
        }
    }

    func deleteKVSecretMetadata(mount: String, path: String) async throws {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        _ = try await requestJSON(method: "DELETE", path: "/v1/\(mount)/metadata/\(Self.encodePath(clean))")
    }

    /// Recursively walks a KV v2 mount and loads custom_metadata descriptions (zero values read).
    func buildSearchIndex(mount: String, maxDepth: Int = 5) async throws -> [SecretItem] {
        var results: [SecretItem] = []

        func walk(prefix: String, depth: Int) async throws {
            guard depth <= maxDepth else { return }
            let entries = try await listKVKeys(mount: mount, prefix: prefix)
            var leaves: [SecretItem] = []
            var folders: [SecretItem] = []
            for entry in entries {
                if entry.isFolder {
                    folders.append(entry)
                } else {
                    leaves.append(entry)
                }
            }
            // Fetch metadata in parallel per folder for fast search across _description and key docs
            await withTaskGroup(of: SecretItem.self) { group in
                for leaf in leaves {
                    group.addTask {
                        var enriched = leaf
                        if let meta = try? await self.fetchKVMetadata(mount: mount, path: leaf.fullPath) {
                            enriched.descriptionText = meta.entryDescription
                            enriched.keyDescriptions = meta.customMetadata
                        }
                        return enriched
                    }
                }
                for await item in group {
                    results.append(item)
                }
            }
            for folder in folders {
                try await walk(prefix: folder.fullPath, depth: depth + 1)
            }
        }

        try await walk(prefix: "", depth: 0)
        results.sort { $0.fullPath.localizedCaseInsensitiveCompare($1.fullPath) == .orderedAscending }
        return results
    }

    // MARK: - Helpers

    private static func encodePath(_ path: String) -> String {
        path.split(separator: "/").map { seg in
            String(seg).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(seg)
        }.joined(separator: "/")
    }

    private static let isoFormatterWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoFormatterBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseDate(_ str: String) -> Date? {
        guard !str.isEmpty else { return nil }
        return isoFormatterWithFractional.date(from: str) ?? isoFormatterBasic.date(from: str)
    }

    static func parseApprovalRequest(_ dict: [String: Any]) -> ApprovalRequest {
        let accessor = dict["accessor"] as? String ?? ""
        let status = dict["status"] as? String ?? "pending"
        let approved = dict["approved"] as? Bool ?? (status == "approved")
        let denied = dict["denied"] as? Bool ?? (status == "denied")
        let operation = dict["request_operation"] as? String ?? "request"
        let path = dict["request_path"] as? String ?? ""
        let reason = dict["reason"] as? String ?? ""
        let creationTime = dict["creation_time"] as? String ?? ""
        let expireTime = dict["expire_time"] as? String ?? ""
        let ttl = dict["ttl"] as? Int ?? 0

        let requesterLabel = formatRequester(dict["request_entity"] as? [String: Any])

        let authList = (dict["authorizations"] as? [[String: Any]] ?? []).map { a in
            ApprovalAuthorization(
                entityID: a["entity_id"] as? String ?? "",
                entityName: a["entity_name"] as? String ?? ""
            )
        }

        var denial: ApprovalDenial?
        if let d = dict["denial"] as? [String: Any] {
            denial = ApprovalDenial(
                timestamp: d["timestamp"] as? String ?? "",
                entityID: d["entity_id"] as? String ?? "",
                entityName: d["entity_name"] as? String ?? "",
                reason: d["reason"] as? String ?? ""
            )
        }

        let reqData = dict["request_data"] as? [String: Any] ?? [:]
        let githubScope = parseGitHubScope(path: path, data: reqData)
        let cloudflareScope = parseCloudflareScope(path: path, data: reqData)

        return ApprovalRequest(
            accessor: accessor,
            status: status,
            approved: approved,
            denied: denied,
            operation: operation,
            path: path,
            reason: reason,
            requesterLabel: requesterLabel,
            creationTime: creationTime,
            expireTime: expireTime,
            expireDate: parseDate(expireTime),
            initialTTL: ttl,
            authorizations: authList,
            denial: denial,
            githubScope: githubScope,
            cloudflareScope: cloudflareScope
        )
    }

    private static func formatRequester(_ entity: [String: Any]?) -> String {
        guard let entity = entity else { return "Unknown requester" }
        if let aliases = entity["aliases"] as? [[String: Any]] {
            for alias in aliases {
                let meta = alias["metadata"] as? [String: Any] ?? [:]
                let machine = (meta["machine"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let roleName = (meta["role_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !machine.isEmpty && !roleName.isEmpty {
                    return "\(machine) (\(roleName))"
                }
                if !machine.isEmpty {
                    return machine
                }
                if !roleName.isEmpty {
                    let aliasName = (alias["name"] as? String) ?? (entity["name"] as? String) ?? "agent"
                    return "\(aliasName) (\(roleName))"
                }
            }
        }
        return (entity["name"] as? String)
            ?? (entity["ID"] as? String)
            ?? (entity["id"] as? String)
            ?? "Unknown requester"
    }

    private static func formatStringList(_ val: Any?) -> String? {
        if let arr = val as? [Any] {
            let items = arr.map { String(describing: $0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return items.isEmpty ? nil : items.joined(separator: ", ")
        }
        if let str = val as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    private static func formatPermissionMap(_ val: Any?) -> String? {
        if let str = val as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let map = val as? [String: Any] {
            let parts = map.keys.sorted().map { "\($0)=\(map[$0]!)" }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
        return nil
    }

    private static func parseGitHubScope(path: String, data: [String: Any]) -> GitHubScopeSummary? {
        guard path.range(of: #"^github[\w-]*/token(/|$)"#, options: .regularExpression) != nil else {
            return nil
        }
        let isPreset = path.range(of: #"^github[\w-]*/token/[^/]+"#, options: .regularExpression) != nil
        let repos = formatStringList(data["repositories"])
        let repoIDs = formatStringList(data["repository_ids"])
        let perms = formatPermissionMap(data["permissions"])
        var inst: String?
        if let rawInst = data["installation_id"], !(rawInst is NSNull) {
            let s = String(describing: rawInst).trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { inst = s }
        } else if let org = data["org_name"] as? String, !org.isEmpty {
            inst = org
        }
        return GitHubScopeSummary(isPresetPath: isPreset, repositories: repos, repositoryIDs: repoIDs, permissions: perms, installation: inst)
    }

    private static func parseCloudflareScope(path: String, data: [String: Any]) -> CloudflareScopeSummary? {
        guard path.range(of: #"^cloudflare[\w-]*/token(/|$)"#, options: .regularExpression) != nil else {
            return nil
        }
        let isPreset = path.range(of: #"^cloudflare[\w-]*/token/[^/]+"#, options: .regularExpression) != nil
        let perms = formatStringList(data["permissions"])
        let zones = formatStringList(data["zones"])
        let buckets = formatStringList(data["buckets"])
        let allZones = (data["all_zones"] as? Bool == true) || ((data["all_zones"] as? String)?.lowercased() == "true")
        var ttl: String?
        if let rawTTL = data["ttl"], !(rawTTL is NSNull) {
            let s = String(describing: rawTTL).trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { ttl = s }
        }
        return CloudflareScopeSummary(isPresetPath: isPreset, permissions: perms, zones: zones, allZones: allZones, buckets: buckets, ttl: ttl)
    }
}
