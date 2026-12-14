import Foundation

enum WorkspaceProfileKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case personal = "personal"
    case work = "work"
    case client = "client"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .personal: return "Personal"
        case .work: return "Work"
        case .client: return "Client"
        case .custom: return "Custom"
        }
    }
}

struct WorkspaceProfile: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let userID: UUID
    var name: String
    var profileKind: WorkspaceProfileKind
    var avatarKey: String
    var accentColorHex: String
    var defaultAntigravityAccountID: UUID?
    var defaultGitHubConnectionID: UUID?
    var isArchived: Bool
    var lastSelectedAt: Date?
    let createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name
        case userID = "user_id"
        case profileKind = "profile_kind"
        case avatarKey = "avatar_key"
        case accentColorHex = "accent_color_hex"
        case defaultAntigravityAccountID = "default_antigravity_account_id"
        case defaultGitHubConnectionID = "default_github_connection_id"
        case isArchived = "is_archived"
        case lastSelectedAt = "last_selected_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

enum AntigravityAuthMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case geminiApiKey = "gemini_api_key"
    case vertexExpressKey = "vertex_express_key"
    case agyCliSession = "agy_cli_session"
    case cloudAdc = "cloud_adc"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .geminiApiKey: return "Gemini / AI Studio Key"
        case .vertexExpressKey: return "Vertex Express Key (AQ.)"
        case .agyCliSession: return "Antigravity CLI Session JSON"
        case .cloudAdc: return "Google Cloud ADC JSON"
        }
    }

    var helperNote: String {
        switch self {
        case .geminiApiKey:
            return "Used by google-antigravity SDK in headless cloud runners."
        case .vertexExpressKey:
            return "Vertex AI Express mode key starting with 'AQ.'."
        case .agyCliSession:
            return "Headless OAuth session exported from `agy login --no-browser`."
        case .cloudAdc:
            return "Google Cloud authorized_user or service_account JSON."
        }
    }
}

enum AccountAuthStatus: String, Codable, Hashable, Sendable {
    case connected
    case expired
    case disconnected
    case error

    var displayLabel: String {
        switch self {
        case .connected: return "Connected"
        case .expired: return "Expired — Reconnect"
        case .disconnected: return "Disconnected"
        case .error: return "Auth Error"
        }
    }
}

struct AntigravityAccount: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let userID: UUID
    let workspaceProfileID: UUID
    var label: String
    var authMode: AntigravityAuthMode
    var accountIdentity: String
    var authStatus: AccountAuthStatus
    var lastValidatedAt: Date?
    var lastError: String?
    let createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, label
        case userID = "user_id"
        case workspaceProfileID = "workspace_profile_id"
        case authMode = "auth_mode"
        case accountIdentity = "account_identity"
        case authStatus = "auth_status"
        case lastValidatedAt = "last_validated_at"
        case lastError = "last_error"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

enum GitHubConnectionMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case fineGrainedPat = "fine_grained_pat"
    case oauthToken = "oauth_token"
    case githubApp = "github_app"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fineGrainedPat: return "Fine-Grained PAT"
        case .oauthToken: return "GitHub OAuth Token"
        case .githubApp: return "GitHub App Installation"
        }
    }
}

struct GitHubConnection: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let userID: UUID
    let workspaceProfileID: UUID
    var connectionMode: GitHubConnectionMode
    var githubAccountLogin: String
    var githubAccountID: Int64?
    var githubInstallationID: Int64?
    var avatarURL: String?
    var authStatus: AccountAuthStatus
    var scopes: [String]
    var lastValidatedAt: Date?
    var lastError: String?
    let createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, scopes
        case userID = "user_id"
        case workspaceProfileID = "workspace_profile_id"
        case connectionMode = "connection_mode"
        case githubAccountLogin = "github_account_login"
        case githubAccountID = "github_account_id"
        case githubInstallationID = "github_installation_id"
        case avatarURL = "avatar_url"
        case authStatus = "auth_status"
        case lastValidatedAt = "last_validated_at"
        case lastError = "last_error"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

enum WorkerExecutionTarget: String, CaseIterable, Codable, Identifiable, Sendable {
    case githubActions = "github_actions"
    case containerWorker = "container_worker"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .githubActions: return "GitHub Actions Cloud Runner"
        case .containerWorker: return "Docker Container / VM Worker"
        }
    }
}

struct CloudWorkerRecord: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let name: String
    let workerKind: String
    let status: String
    let endpointURL: String?
    let lastHeartbeatAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, status
        case workerKind = "worker_kind"
        case endpointURL = "endpoint_url"
        case lastHeartbeatAt = "last_heartbeat_at"
    }
}
