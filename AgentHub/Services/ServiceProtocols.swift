import Foundation

struct NewTaskSubmission: Sendable {
    let repository: RepositoryProject
    let providerKind: CodingProviderKind
    let selectedModel: String
    let prompt: String
    let baseBranch: String
    let autoFallbackEnabled: Bool

    init(
        repository: RepositoryProject,
        providerKind: CodingProviderKind,
        selectedModel: String,
        prompt: String,
        baseBranch: String,
        autoFallbackEnabled: Bool = false
    ) {
        self.repository = repository
        self.providerKind = providerKind
        self.selectedModel = selectedModel
        self.prompt = prompt
        self.baseBranch = baseBranch
        self.autoFallbackEnabled = autoFallbackEnabled
    }
}

/// Contract for task lifecycle, conversation persistence, logs, revisions, and GitHub approval.
/// Phase 1 implements this with `MockTaskService`. Phase 2+ will provide `SupabaseTaskService`.
@MainActor
protocol TaskServiceProtocol: AnyObject {
    func fetchTasks() async throws -> [AgentTask]
    func fetchTask(id: UUID) async throws -> AgentTask?
    func submitNewTask(_ submission: NewTaskSubmission) async throws -> AgentTask
    func requestChanges(taskID: UUID, feedback: String) async throws -> AgentTask
    func approveVersion(taskID: UUID) async throws -> AgentTask
    func approveAndPush(taskID: UUID) async throws -> AgentTask
    func createPullRequest(taskID: UUID, title: String, body: String) async throws -> AgentTask
    func cancelTask(taskID: UUID) async throws -> AgentTask
    func resetMockData() async
}

/// Contract for listing connected GitHub App repositories and instructions.
/// Phase 1 uses `MockRepositoryService`. Phase 2+ will sync via Supabase + GitHub App backend.
@MainActor
protocol RepositoryServiceProtocol: AnyObject {
    func fetchRepositories() async throws -> [RepositoryProject]
    func refreshRepositories() async throws -> [RepositoryProject]
    func updateDefaultProvider(repositoryID: UUID, provider: CodingProviderKind) async throws -> RepositoryProject
}

/// Contract for inspecting available coding providers (`GeminiProvider`, `AntigravitySDKProvider`, `FutureManagedAntigravityProvider`).
@MainActor
protocol CodingProviderRegistryProtocol: AnyObject {
    func availableProviders() -> [CodingProviderProfile]
    func profile(for kind: CodingProviderKind) -> CodingProviderProfile
}

/// Contract for checking preview deployment metadata and validating cloud HTTPS preview URLs.
@MainActor
protocol PreviewServiceProtocol: AnyObject {
    func validatePreviewURL(_ url: URL?) -> Bool
    func fetchPreviewDeployment(for taskID: UUID) async throws -> PreviewDeployment?
}
