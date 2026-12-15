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
        case .agyCliSession: return "Google AI Pro OAuth (agy CLI on Host/VM)"
        case .geminiApiKey: return "Google AI Studio Key (AIza...)"
        case .vertexExpressKey: return "Vertex Express Key (AQ. · Paid Billing)"
        case .cloudAdc: return "Google Cloud ADC JSON (GCP)"
        }
    }

    var helperNote: String {
        switch self {
        case .agyCliSession:
            return "Uses the official `agy` CLI signed in once via `agy login` / `agy login --no-browser` on your own persistent cloud VM or always-on Mac/Linux host. Preserves your Google AI Pro quota with zero Vertex AI or Gemini API billing."
        case .geminiApiKey:
            return "Official google-antigravity SDK key (AIza...) with Google AI Studio. Works in stateless GitHub Actions runners."
        case .vertexExpressKey:
            return "Vertex AI Express key (AQ.) — requires Vertex AI API and Cloud Billing enabled on your GCP project."
        case .cloudAdc:
            return "Google Cloud authorized_user or service_account JSON for Vertex AI billed projects."
        }
    }

    var isCloudSupported: Bool {
        true
    }

    var requiresSecretInput: Bool {
        self != .agyCliSession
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

struct CloudWorkerAgyUsage: Hashable, Codable, Sendable {
    let available: Bool?
    let source: String?
    let windows: [AntigravityQuotaWindow]?
    let capturedAt: String?

    enum CodingKeys: String, CodingKey {
        case available, source, windows
        case capturedAt = "captured_at"
    }
}

struct CloudWorkerCapabilities: Hashable, Codable, Sendable {
    let providers: [String]?
    let runner: String?
    let platform: String?
    let activeTasks: Int?
    let nodeVersion: String?
    let workspaceRoot: String?
    let discoveredWorkspacesCount: Int?
    let liveWorkspacesCount: Int?
    let agyCliVersion: String?
    let startedAt: String?
    let uptimeSeconds: Int?
    let tunnelConnected: Bool?
    let tunnelProvider: String?
    let ideRunning: Bool?
    let activeWindowName: String?
    let activeWindowPath: String?
    let agyUsage: CloudWorkerAgyUsage?

    enum CodingKeys: String, CodingKey {
        case providers, runner, platform
        case activeTasks = "active_tasks"
        case nodeVersion = "node_version"
        case workspaceRoot = "workspace_root"
        case discoveredWorkspacesCount = "discovered_workspaces_count"
        case liveWorkspacesCount = "live_workspaces_count"
        case agyCliVersion = "agy_cli_version"
        case startedAt = "started_at"
        case uptimeSeconds = "uptime_seconds"
        case tunnelConnected = "tunnel_connected"
        case tunnelProvider = "tunnel_provider"
        case ideRunning = "ide_running"
        case activeWindowName = "active_window_name"
        case activeWindowPath = "active_window_path"
        case agyUsage = "agy_usage"
    }

    var formattedUptime: String {
        guard let seconds = uptimeSeconds, seconds >= 0 else { return "Unavailable" }
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(seconds % 60)s" }
        return "\(seconds)s"
    }
}

struct CloudWorkerRecord: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let name: String
    let workerKind: String
    let status: String
    let endpointURL: String?
    let capabilities: CloudWorkerCapabilities?
    let lastHeartbeatAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, status, capabilities
        case workerKind = "worker_kind"
        case endpointURL = "endpoint_url"
        case lastHeartbeatAt = "last_heartbeat_at"
    }

    var isRecentlyReachable: Bool {
        (status == "online" || status == "busy") && Date().timeIntervalSince(lastHeartbeatAt) < 120
    }

    var isTunnelActive: Bool {
        if let connected = capabilities?.tunnelConnected {
            return connected
        }
        guard let url = endpointURL?.lowercased() else { return false }
        return url.hasPrefix("https://")
    }
}

struct WorkspaceChangedFile: Identifiable, Hashable, Codable, Sendable {
    var id: String { "\(status)-\(path)" }
    let status: String
    let path: String
}

struct WorkspaceFileEvent: Identifiable, Hashable, Codable, Sendable {
    var id: String { "\(at)-\(source)-\(action)-\(filePath)" }
    let filePath: String
    let action: String
    let source: String
    let at: String

    enum CodingKeys: String, CodingKey {
        case action, source, at
        case filePath = "file_path"
    }

    var parsedDate: Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: at) {
            return date
        }
        return ISO8601DateFormatter().date(from: at)
    }
}

struct CloudWorkspaceRecord: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let userID: UUID
    let workspaceProfileID: UUID?
    let repositoryID: UUID?
    let name: String?
    let projectKind: String?
    let workerName: String?
    let workspacePath: String
    let currentBranch: String
    let gitRemoteURL: String?
    let framework: String?
    let isDirty: Bool?
    let changedFilesSummary: [WorkspaceChangedFile]?
    let recentFileEvents: [WorkspaceFileEvent]?
    let recentlyModifiedFile: String?
    let recentlyModifiedAt: Date?
    let lastAgentFile: String?
    let lastAgentAction: String?
    let lastAgentAt: Date?
    let activeEditorFile: String?
    let previewURL: String?
    let lastSyncedSHA: String?
    let status: String
    let isLiveOpen: Bool?
    let isFocusedWindow: Bool?
    let liveSource: String?
    let windowID: String?
    let processID: Int?
    let osWindowHandle: String?
    let activeSessionIDs: [String]?
    let closedAt: Date?
    let lastActiveAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, framework, status
        case userID = "user_id"
        case workspaceProfileID = "workspace_profile_id"
        case repositoryID = "repository_id"
        case projectKind = "project_kind"
        case workerName = "worker_name"
        case workspacePath = "workspace_path"
        case currentBranch = "current_branch"
        case gitRemoteURL = "git_remote_url"
        case isDirty = "is_dirty"
        case changedFilesSummary = "changed_files_summary"
        case recentFileEvents = "recent_file_events"
        case recentlyModifiedFile = "recently_modified_file"
        case recentlyModifiedAt = "recently_modified_at"
        case lastAgentFile = "last_agent_file"
        case lastAgentAction = "last_agent_action"
        case lastAgentAt = "last_agent_at"
        case activeEditorFile = "active_editor_file"
        case previewURL = "preview_url"
        case lastSyncedSHA = "last_synced_sha"
        case isLiveOpen = "is_live_open"
        case isFocusedWindow = "is_focused_window"
        case liveSource = "live_source"
        case windowID = "window_id"
        case processID = "process_id"
        case osWindowHandle = "os_window_handle"
        case activeSessionIDs = "active_session_ids"
        case closedAt = "closed_at"
        case lastActiveAt = "last_active_at"
    }

    var shortWindowID: String {
        if let windowID, !windowID.isEmpty {
            return windowID
        }
        return "win_\(String(id.uuidString.prefix(8)).lowercased())"
    }

    var sessionIdentifiers: [String] {
        activeSessionIDs ?? []
    }

    var isEffectivelyLiveOpen: Bool {
        if let isLiveOpen {
            return isLiveOpen
        }
        return status.uppercased() == "ACTIVE"
    }

    var liveStatusLabel: String {
        if isFocusedWindow == true { return "Focused" }
        if isEffectivelyLiveOpen { return "Open" }
        return "Saved"
    }

    var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        let parts = workspacePath.split(whereSeparator: { $0 == "/" || $0 == "\\" })
        return parts.last.map(String.init) ?? workspacePath
    }

    var verifiedPreviewURL: URL? {
        guard let raw = previewURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              !["localhost", "127.0.0.1", "0.0.0.0", "::1"].contains(host),
              !host.hasSuffix(".local") else {
            return nil
        }
        return url
    }
}

enum LocalCloneStatus: String, Codable, Hashable, Sendable {
    case pending = "PENDING"
    case confirmed = "CONFIRMED"
    case cloned = "CLONED"
    case dismissed = "DISMISSED"
    case failed = "FAILED"

    var displayLabel: String {
        switch self {
        case .pending: return "Awaiting Laptop"
        case .confirmed: return "Confirmed"
        case .cloned: return "Cloned Locally"
        case .dismissed: return "Dismissed"
        case .failed: return "Clone Failed"
        }
    }
}

struct LocalCloneRequest: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let userID: UUID
    let workspaceProfileID: UUID?
    let repositoryID: UUID?
    let repoFullName: String
    let cloneURL: String
    let defaultBranch: String
    let targetFolderSuggestion: String
    var localPath: String?
    var companionDeviceID: String?
    var status: LocalCloneStatus
    var errorMessage: String?
    let createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, status
        case userID = "user_id"
        case workspaceProfileID = "workspace_profile_id"
        case repositoryID = "repository_id"
        case repoFullName = "repo_full_name"
        case cloneURL = "clone_url"
        case defaultBranch = "default_branch"
        case targetFolderSuggestion = "target_folder_suggestion"
        case localPath = "local_path"
        case companionDeviceID = "companion_device_id"
        case errorMessage = "error_message"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

enum CompanionSyncStatus: String, Codable, Hashable, Sendable {
    case synced = "SYNCED"
    case localAhead = "LOCAL_AHEAD"
    case cloudAhead = "CLOUD_AHEAD"
    case conflict = "CONFLICT"
    case dirtyUncommitted = "DIRTY_UNCOMMITTED"
    case offline = "OFFLINE"

    var displayLabel: String {
        switch self {
        case .synced: return "Synced"
        case .localAhead: return "Local Ahead"
        case .cloudAhead: return "Cloud Ahead"
        case .conflict: return "Conflict Detected"
        case .dirtyUncommitted: return "Uncommitted Local Work"
        case .offline: return "Offline"
        }
    }
}

struct CompanionSyncEvent: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let userID: UUID
    let workspaceProfileID: UUID?
    let repositoryID: UUID
    let deviceID: String
    let deviceName: String
    let localPath: String
    let branch: String
    let lastCloudSHA: String?
    let lastLocalSHA: String?
    let conflictFiles: [String]
    let syncStatus: CompanionSyncStatus
    let lastError: String?
    let lastSeenAt: Date

    enum CodingKeys: String, CodingKey {
        case id, branch
        case userID = "user_id"
        case workspaceProfileID = "workspace_profile_id"
        case repositoryID = "repository_id"
        case deviceID = "device_id"
        case deviceName = "device_name"
        case localPath = "local_path"
        case lastCloudSHA = "last_cloud_sha"
        case lastLocalSHA = "last_local_sha"
        case conflictFiles = "conflict_files"
        case syncStatus = "sync_status"
        case lastError = "last_error"
        case lastSeenAt = "last_seen_at"
    }
}

struct CreateNewProjectRequest: Sendable {
    let workspaceProfileID: UUID
    let githubConnectionID: UUID?
    let antigravityAccountID: UUID?
    let name: String
    let description: String
    let organization: String?
    let isPrivate: Bool
    let technology: String
    let initialPrompt: String
    let executionTarget: WorkerExecutionTarget
    let authorizePush: Bool
    let queueLocalClone: Bool
}

struct CreateNewProjectResult: Sendable {
    let repository: RepositoryProject
    let task: AgentTask
    let dispatched: Bool
    let cloneRequestQueued: Bool
}
