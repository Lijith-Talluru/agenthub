import Foundation

struct AgentQuestion: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let taskID: UUID
    let questionText: String
    let contextSummary: String?
    var status: String
    var userReply: String?
    let createdAt: Date
    var answeredAt: Date?

    var isPending: Bool {
        status.lowercased() == "pending"
    }
}

struct ProjectMemory: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let repositoryID: UUID
    var summary: String
    var architectureNotes: String?
    var preferences: [String]
    var updatedAt: Date
}

struct RepoTreeEntry: Identifiable, Hashable, Codable, Sendable {
    var id: String { path }
    let path: String
    let type: String
    let sha: String?
    let size: Int?

    init(path: String, type: String, sha: String? = nil, size: Int? = nil) {
        self.path = path
        self.type = type
        self.sha = sha
        self.size = size
    }

    var isDirectory: Bool { type == "tree" || type == "dir" }
    var name: String { path.split(separator: "/").last.map(String.init) ?? path }
}

struct RepoBranchInfo: Identifiable, Hashable, Codable, Sendable {
    var id: String { name }
    let name: String
    let commitSHA: String
    let isProtected: Bool
}

struct AntigravityQuotaWindow: Codable, Hashable, Sendable, Identifiable {
    var id: String { "\(scope)-\(window)" }
    let scope: String
    let window: String
    let remaining: String
    let resetAt: String?
}

struct AntigravityTurnUsage: Codable, Hashable, Sendable {
    let inputTokens: Int?
    let outputTokens: Int?
    let cachedReadTokens: Int?
    let thoughtTokens: Int?
    let totalTokens: Int?
}

struct AntigravityTierMetadata: Codable, Hashable, Sendable {
    let id: String?
    let name: String?
}

struct AntigravityUsageTelemetry: Codable, Hashable, Sendable {
    let tier: AntigravityTierMetadata?
    let model: String?
    let turnUsage: AntigravityTurnUsage?
    let quotaSnapshots: [AntigravityQuotaWindow]?
    let capturedAt: String?
}

struct AgentTask: Identifiable, Hashable, Codable, Sendable {
    static let reviewPromptMessage = "Your latest version is ready! Review the preview. Would you like any changes?"

    let id: UUID
    let displayNumber: Int
    var title: String
    let repositoryID: UUID
    let repositoryName: String
    let baseBranch: String
    var featureBranch: String
    let providerKind: CodingProviderKind
    let selectedModel: String
    var status: TaskStatus
    var progress: Double
    var revisionCount: Int
    let createdAt: Date
    var updatedAt: Date
    var messages: [ConversationMessage]
    var logs: [ExecutionLogEntry]
    var changedFiles: [CodeChangeFile]
    var testSummary: TestRunSummary?
    var preview: PreviewDeployment?
    var commitSHA: String?
    var pullRequestNumber: Int?
    var pullRequestURL: URL?
    var errorMessage: String?
    var retryCount: Int
    var lastCheckpointStage: String?
    var rollbackCommitSHA: String?
    var pendingQuestions: [AgentQuestion]
    var workspaceProfileID: UUID?
    var antigravityAccountID: UUID?
    var githubConnectionID: UUID?
    var executionTarget: WorkerExecutionTarget
    var planSummary: String?
    var agentExplanation: String?
    var antigravitySessionID: String?
    var authorizePush: Bool
    var isPaused: Bool
    var antigravityTier: String?
    var lastUsageSnapshot: AntigravityUsageTelemetry?
    var localWorkspaceID: UUID?
    var localWorkspacePath: String?
    var windowID: String?
    var acpCwd: String?

    init(
        id: UUID,
        displayNumber: Int,
        title: String,
        repositoryID: UUID,
        repositoryName: String,
        baseBranch: String,
        featureBranch: String,
        providerKind: CodingProviderKind,
        selectedModel: String,
        status: TaskStatus,
        progress: Double,
        revisionCount: Int,
        createdAt: Date,
        updatedAt: Date,
        messages: [ConversationMessage],
        logs: [ExecutionLogEntry],
        changedFiles: [CodeChangeFile],
        testSummary: TestRunSummary? = nil,
        preview: PreviewDeployment? = nil,
        commitSHA: String? = nil,
        pullRequestNumber: Int? = nil,
        pullRequestURL: URL? = nil,
        errorMessage: String? = nil,
        retryCount: Int = 0,
        lastCheckpointStage: String? = nil,
        rollbackCommitSHA: String? = nil,
        pendingQuestions: [AgentQuestion] = [],
        workspaceProfileID: UUID? = nil,
        antigravityAccountID: UUID? = nil,
        githubConnectionID: UUID? = nil,
        executionTarget: WorkerExecutionTarget = .githubActions,
        planSummary: String? = nil,
        agentExplanation: String? = nil,
        antigravitySessionID: String? = nil,
        authorizePush: Bool = false,
        isPaused: Bool = false,
        antigravityTier: String? = nil,
        lastUsageSnapshot: AntigravityUsageTelemetry? = nil,
        localWorkspaceID: UUID? = nil,
        localWorkspacePath: String? = nil,
        windowID: String? = nil,
        acpCwd: String? = nil
    ) {
        self.id = id
        self.displayNumber = displayNumber
        self.title = title
        self.repositoryID = repositoryID
        self.repositoryName = repositoryName
        self.baseBranch = baseBranch
        self.featureBranch = featureBranch
        self.providerKind = providerKind
        self.selectedModel = selectedModel
        self.status = status
        self.progress = progress
        self.revisionCount = revisionCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
        self.logs = logs
        self.changedFiles = changedFiles
        self.testSummary = testSummary
        self.preview = preview
        self.commitSHA = commitSHA
        self.pullRequestNumber = pullRequestNumber
        self.pullRequestURL = pullRequestURL
        self.errorMessage = errorMessage
        self.retryCount = retryCount
        self.lastCheckpointStage = lastCheckpointStage
        self.rollbackCommitSHA = rollbackCommitSHA
        self.pendingQuestions = pendingQuestions
        self.workspaceProfileID = workspaceProfileID
        self.antigravityAccountID = antigravityAccountID
        self.githubConnectionID = githubConnectionID
        self.executionTarget = executionTarget
        self.planSummary = planSummary
        self.agentExplanation = agentExplanation
        self.antigravitySessionID = antigravitySessionID
        self.authorizePush = authorizePush
        self.isPaused = isPaused
        self.antigravityTier = antigravityTier
        self.lastUsageSnapshot = lastUsageSnapshot
        self.localWorkspaceID = localWorkspaceID
        self.localWorkspacePath = localWorkspacePath
        self.windowID = windowID
        self.acpCwd = acpCwd
    }

    var totalAdditions: Int {
        changedFiles.reduce(0) { $0 + $1.additions }
    }

    var totalDeletions: Int {
        changedFiles.reduce(0) { $0 + $1.deletions }
    }

    var hasReadyPreview: Bool {
        preview?.status == .ready && preview?.url != nil
    }
}

/// Non-secret user preferences and Phase 2+ endpoint placeholders.
/// Secrets (service-role keys, GitHub tokens, AI API keys) are NEVER stored in the iOS app.
struct BackendReadinessSettings: Codable, Equatable, Sendable {
    var supabaseProjectURL: String
    var supabaseAnonKeyPlaceholder: String
    var defaultProvider: CodingProviderKind
    var defaultTimeoutMinutes: Int
    var previewRetentionDays: Int
    var autoOpenPreviewOnReady: Bool
    var showSimulatedPreviewViewport: Bool

    static let `default` = BackendReadinessSettings(
        supabaseProjectURL: "",
        supabaseAnonKeyPlaceholder: "",
        defaultProvider: .antigravitySDK,
        defaultTimeoutMinutes: 20,
        previewRetentionDays: 7,
        autoOpenPreviewOnReady: false,
        showSimulatedPreviewViewport: true
    )

    var isSupabaseConfigured: Bool {
        guard let url = URL(string: supabaseProjectURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              url.host != nil else {
            return false
        }
        return !supabaseAnonKeyPlaceholder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
