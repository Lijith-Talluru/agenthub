import Foundation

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
