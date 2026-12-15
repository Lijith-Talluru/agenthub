import Foundation
import Observation

@MainActor
@Observable
final class WorkspaceStore {
    private static let lastProfileDefaultsKey = "agenthub.last_selected_profile_id.v1"

    private let client: SupabaseHTTPClient
    private let isLiveProvider: () -> Bool

    var profiles: [WorkspaceProfile] = []
    var activeProfile: WorkspaceProfile?
    var antigravityAccounts: [AntigravityAccount] = []
    var githubConnections: [GitHubConnection] = []
    var allWorkers: [CloudWorkerRecord] = []
    var onlineWorkers: [CloudWorkerRecord] = []
    var cloudWorkspaces: [CloudWorkspaceRecord] = []

    var primaryWorker: CloudWorkerRecord? {
        onlineWorkers.first ?? allWorkers.first
    }
    var localCloneRequests: [LocalCloneRequest] = []
    var companionSyncEvents: [CompanionSyncEvent] = []

    var isLoadingProfiles = false
    var isSwitchingProfile = false
    var errorMessage: String?

    init(client: SupabaseHTTPClient, isLiveProvider: @escaping () -> Bool) {
        self.client = client
        self.isLiveProvider = isLiveProvider
    }

    var activeAntigravityAccount: AntigravityAccount? {
        if let defID = activeProfile?.defaultAntigravityAccountID,
           let match = antigravityAccounts.first(where: { $0.id == defID }) {
            return match
        }
        return antigravityAccounts.first(where: { $0.authStatus == .connected }) ?? antigravityAccounts.first
    }

    var activeGitHubConnection: GitHubConnection? {
        if let defID = activeProfile?.defaultGitHubConnectionID,
           let match = githubConnections.first(where: { $0.id == defID }) {
            return match
        }
        return githubConnections.first(where: { $0.authStatus == .connected }) ?? githubConnections.first
    }

    func persistedLastProfileID() -> UUID? {
        guard let raw = UserDefaults.standard.string(forKey: Self.lastProfileDefaultsKey) else { return nil }
        return UUID(uuidString: raw)
    }

    func loadProfiles() async {
        guard isLiveProvider() else {
            profiles = []
            activeProfile = nil
            antigravityAccounts = []
            githubConnections = []
            return
        }
        isLoadingProfiles = true
        errorMessage = nil
        defer { isLoadingProfiles = false }

        do {
            let fetched: [WorkspaceProfile] = try await client.restGet(
                "workspace_profiles",
                queryItems: [
                    URLQueryItem(name: "is_archived", value: "eq.false"),
                    URLQueryItem(name: "order", value: "created_at.asc")
                ]
            )
            profiles = fetched

            // Auto-select persisted or first verified workspace; silently provision one if user has none.
            if let currentID = activeProfile?.id,
               let refreshed = fetched.first(where: { $0.id == currentID }) {
                activeProfile = refreshed
            } else if activeProfile == nil,
                      let rememberedID = persistedLastProfileID(),
                      let verified = fetched.first(where: { $0.id == rememberedID }) {
                await selectProfile(verified)
            } else if activeProfile == nil, let first = fetched.first {
                await selectProfile(first)
            } else if activeProfile == nil, fetched.isEmpty {
                let primary = try await createProfile(name: "SparkFlow Cloud", kind: .personal, avatarKey: "mascot-sakura")
                await selectProfile(primary)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func selectProfile(_ profile: WorkspaceProfile) async {
        guard isLiveProvider() else { return }
        isSwitchingProfile = true
        errorMessage = nil
        antigravityAccounts = []
        githubConnections = []
        defer { isSwitchingProfile = false }

        do {
            struct PatchSelectedBody: Encodable {
                let last_selected_at: Date
            }
            let verifiedRows: [WorkspaceProfile] = try await client.restPatch(
                "workspace_profiles",
                queryItems: [URLQueryItem(name: "id", value: "eq.\(profile.id.uuidString)")],
                body: PatchSelectedBody(last_selected_at: Date())
            )
            let verified = verifiedRows.first ?? profile
            activeProfile = verified
            UserDefaults.standard.set(verified.id.uuidString, forKey: Self.lastProfileDefaultsKey)
            await loadAccountsForActiveProfile()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearActiveWorkspaceState() {
        profiles = []
        activeProfile = nil
        antigravityAccounts = []
        githubConnections = []
        allWorkers = []
        onlineWorkers = []
        cloudWorkspaces = []
        localCloneRequests = []
        companionSyncEvents = []
        UserDefaults.standard.removeObject(forKey: Self.lastProfileDefaultsKey)
    }

    func createProfile(name: String, kind: WorkspaceProfileKind, avatarKey: String) async throws -> WorkspaceProfile {
        guard let userID = client.currentSession?.userID else {
            throw SupabaseClientError.unauthenticated
        }
        struct InsertBody: Encodable {
            let user_id: UUID
            let name: String
            let profile_kind: String
            let avatar_key: String
        }
        let rows: [WorkspaceProfile] = try await client.restPost(
            "workspace_profiles",
            body: InsertBody(user_id: userID, name: name, profile_kind: kind.rawValue, avatar_key: avatarKey)
        )
        guard let created = rows.first else { throw SupabaseClientError.invalidResponse }
        profiles.append(created)
        return created
    }

    func updateProfile(_ profile: WorkspaceProfile) async throws {
        struct PatchBody: Encodable {
            let name: String
            let profile_kind: String
            let avatar_key: String
        }
        let rows: [WorkspaceProfile] = try await client.restPatch(
            "workspace_profiles",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(profile.id.uuidString)")],
            body: PatchBody(
                name: profile.name,
                profile_kind: profile.profileKind.rawValue,
                avatar_key: profile.avatarKey
            )
        )
        guard let updated = rows.first else { throw SupabaseClientError.invalidResponse }
        if let idx = profiles.firstIndex(where: { $0.id == updated.id }) {
            profiles[idx] = updated
        }
        if activeProfile?.id == updated.id {
            activeProfile = updated
        }
    }

    func deleteProfile(_ profileID: UUID) async throws {
        try await client.restDelete(
            "workspace_profiles",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(profileID.uuidString)")]
        )
        profiles.removeAll { $0.id == profileID }
        if activeProfile?.id == profileID {
            activeProfile = nil
            antigravityAccounts = []
            githubConnections = []
            UserDefaults.standard.removeObject(forKey: Self.lastProfileDefaultsKey)
        }
    }

    func loadAccountsForActiveProfile() async {
        guard isLiveProvider(), let profileID = activeProfile?.id else {
            antigravityAccounts = []
            githubConnections = []
            return
        }
        async let agFetch: [AntigravityAccount] = client.restGet(
            "antigravity_accounts",
            queryItems: [
                URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"),
                URLQueryItem(name: "order", value: "created_at.desc")
            ]
        )
        async let ghFetch: [GitHubConnection] = client.restGet(
            "github_connections",
            queryItems: [
                URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"),
                URLQueryItem(name: "order", value: "created_at.desc")
            ]
        )
        async let workerFetch: [CloudWorkerRecord] = client.restGet(
            "cloud_workers",
            queryItems: [
                URLQueryItem(name: "order", value: "last_heartbeat_at.desc"),
                URLQueryItem(name: "limit", value: "10")
            ]
        )
        antigravityAccounts = (try? await agFetch) ?? []
        githubConnections = (try? await ghFetch) ?? []
        let fetchedWorkers = (try? await workerFetch) ?? []
        allWorkers = fetchedWorkers
        onlineWorkers = fetchedWorkers.filter(\.isRecentlyReachable)
        await loadCompanionStateForActiveProfile()
    }

    func loadCompanionStateForActiveProfile() async {
        guard isLiveProvider(), let profileID = activeProfile?.id else {
            cloudWorkspaces = []
            localCloneRequests = []
            companionSyncEvents = []
            return
        }
        async let cwFetch: [CloudWorkspaceRecord] = client.restGet(
            "cloud_workspaces",
            queryItems: [
                URLQueryItem(name: "or", value: "(workspace_profile_id.eq.\(profileID.uuidString),workspace_profile_id.is.null)"),
                URLQueryItem(name: "order", value: "last_active_at.desc")
            ]
        )
        async let lcFetch: [LocalCloneRequest] = client.restGet(
            "local_clone_requests",
            queryItems: [
                URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"),
                URLQueryItem(name: "order", value: "created_at.desc")
            ]
        )
        async let csFetch: [CompanionSyncEvent] = client.restGet(
            "companion_sync_events",
            queryItems: [
                URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"),
                URLQueryItem(name: "order", value: "last_seen_at.desc")
            ]
        )
        let rawWorkspaces = (try? await cwFetch) ?? []
        var dedupedByPath: [String: CloudWorkspaceRecord] = [:]
        var orderedPaths: [String] = []
        for ws in rawWorkspaces {
            let key = ws.workspacePath.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let existing = dedupedByPath[key] {
                let replaceExisting =
                    (!existing.isEffectivelyLiveOpen && ws.isEffectivelyLiveOpen)
                    || (existing.isFocusedWindow != true && ws.isFocusedWindow == true)
                    || (existing.isEffectivelyLiveOpen == ws.isEffectivelyLiveOpen && ws.lastActiveAt > existing.lastActiveAt)
                if replaceExisting {
                    dedupedByPath[key] = ws
                }
            } else {
                orderedPaths.append(key)
                dedupedByPath[key] = ws
            }
        }
        cloudWorkspaces = orderedPaths.compactMap { dedupedByPath[$0] }
        localCloneRequests = (try? await lcFetch) ?? []
        companionSyncEvents = (try? await csFetch) ?? []
    }

    func dismissCloneRequest(_ requestID: UUID) async {
        struct PatchBody: Encodable { let status = "DISMISSED" }
        _ = try? await client.restPatch(
            "local_clone_requests",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(requestID.uuidString)")],
            body: PatchBody()
        ) as [LocalCloneRequest]
        localCloneRequests.removeAll { $0.id == requestID }
    }

    func connectAntigravity(label: String, authMode: AntigravityAuthMode, secret: String, accountIdentity: String? = nil) async throws {
        guard let profileID = activeProfile?.id else {
            throw SupabaseClientError.invalidResponse
        }
        struct Body: Encodable {
            let action = "connect_antigravity"
            let workspace_profile_id: UUID
            let label: String
            let auth_mode: String
            let account_identity: String?
            let credential_secret: String
        }
        struct Resp: Decodable { let account: AntigravityAccount }
        let res: Resp = try await client.invokeFunction(
            "manage-accounts",
            body: Body(
                workspace_profile_id: profileID,
                label: label,
                auth_mode: authMode.rawValue,
                account_identity: accountIdentity,
                credential_secret: secret
            )
        )
        if let idx = antigravityAccounts.firstIndex(where: { $0.id == res.account.id }) {
            antigravityAccounts[idx] = res.account
        } else {
            antigravityAccounts.insert(res.account, at: 0)
        }
        await loadProfiles()
    }

    func validateAntigravity(accountID: UUID) async throws -> Bool {
        guard let profileID = activeProfile?.id else { return false }
        struct Body: Encodable {
            let action = "validate_antigravity"
            let workspace_profile_id: UUID
            let account_id: UUID
        }
        struct Resp: Decodable {
            let account: AntigravityAccount
            let valid: Bool
        }
        let res: Resp = try await client.invokeFunction(
            "manage-accounts",
            body: Body(workspace_profile_id: profileID, account_id: accountID)
        )
        if let idx = antigravityAccounts.firstIndex(where: { $0.id == res.account.id }) {
            antigravityAccounts[idx] = res.account
        }
        return res.valid
    }

    func disconnectAntigravity(accountID: UUID) async throws {
        guard let profileID = activeProfile?.id else { return }
        struct Body: Encodable {
            let action = "disconnect_antigravity"
            let workspace_profile_id: UUID
            let account_id: UUID
        }
        struct Resp: Decodable { let account: AntigravityAccount }
        let res: Resp = try await client.invokeFunction(
            "manage-accounts",
            body: Body(workspace_profile_id: profileID, account_id: accountID)
        )
        if let idx = antigravityAccounts.firstIndex(where: { $0.id == res.account.id }) {
            antigravityAccounts[idx] = res.account
        }
    }

    func setDefaultAntigravity(accountID: UUID) async throws {
        guard let profileID = activeProfile?.id else { return }
        struct PatchBody: Encodable { let default_antigravity_account_id: UUID }
        let rows: [WorkspaceProfile] = try await client.restPatch(
            "workspace_profiles",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(profileID.uuidString)")],
            body: PatchBody(default_antigravity_account_id: accountID)
        )
        if let updated = rows.first {
            activeProfile = updated
            if let idx = profiles.firstIndex(where: { $0.id == updated.id }) {
                profiles[idx] = updated
            }
        }
    }

    func connectGitHub(mode: GitHubConnectionMode, token: String) async throws {
        guard let profileID = activeProfile?.id else {
            throw SupabaseClientError.invalidResponse
        }
        struct Body: Encodable {
            let action = "connect_github"
            let workspace_profile_id: UUID
            let connection_mode: String
            let github_token: String
        }
        struct Resp: Decodable { let connection: GitHubConnection }
        let res: Resp = try await client.invokeFunction(
            "manage-accounts",
            body: Body(workspace_profile_id: profileID, connection_mode: mode.rawValue, github_token: token)
        )
        if let idx = githubConnections.firstIndex(where: { $0.id == res.connection.id }) {
            githubConnections[idx] = res.connection
        } else {
            githubConnections.insert(res.connection, at: 0)
        }
        await loadProfiles()
    }

    func disconnectGitHub(connectionID: UUID) async throws {
        guard let profileID = activeProfile?.id else { return }
        struct Body: Encodable {
            let action = "disconnect_github"
            let workspace_profile_id: UUID
            let account_id: UUID
        }
        struct Resp: Decodable { let connection: GitHubConnection }
        let res: Resp = try await client.invokeFunction(
            "manage-accounts",
            body: Body(workspace_profile_id: profileID, account_id: connectionID)
        )
        if let idx = githubConnections.firstIndex(where: { $0.id == res.connection.id }) {
            githubConnections[idx] = res.connection
        }
    }
}
