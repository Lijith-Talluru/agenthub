import Foundation

struct NewTaskSubmission: Sendable {
    let repository: RepositoryProject?
    let localWorkspace: CloudWorkspaceRecord?
    let providerKind: CodingProviderKind
    let selectedModel: String
    let prompt: String
    let baseBranch: String
    let autoFallbackEnabled: Bool
    let workspaceProfileID: UUID?
    let antigravityAccountID: UUID?
    let githubConnectionID: UUID?
    let executionTarget: WorkerExecutionTarget

    init(
        repository: RepositoryProject? = nil,
        localWorkspace: CloudWorkspaceRecord? = nil,
        providerKind: CodingProviderKind,
        selectedModel: String,
        prompt: String,
        baseBranch: String,
        autoFallbackEnabled: Bool = false,
        workspaceProfileID: UUID? = nil,
        antigravityAccountID: UUID? = nil,
        githubConnectionID: UUID? = nil,
        executionTarget: WorkerExecutionTarget = .githubActions
    ) {
        self.repository = repository
        self.localWorkspace = localWorkspace
        self.providerKind = providerKind
        self.selectedModel = selectedModel
        self.prompt = prompt
        self.baseBranch = baseBranch
        self.autoFallbackEnabled = autoFallbackEnabled
        self.workspaceProfileID = workspaceProfileID
        self.antigravityAccountID = antigravityAccountID
        self.githubConnectionID = githubConnectionID
        self.executionTarget = executionTarget
    }

    var targetDisplayName: String {
        repository?.fullName ?? localWorkspace?.displayName ?? "Local Workspace"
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
    func retryTask(taskID: UUID) async throws -> AgentTask
    func rollbackTask(taskID: UUID) async throws -> AgentTask
    func answerQuestion(taskID: UUID, questionID: UUID?, reply: String) async throws -> AgentTask
    func resetMockData() async
}

/// Contract for browsing GitHub repository files, branches, and persistent project memory.
@MainActor
protocol ProjectExplorerServiceProtocol: AnyObject {
    func fetchTree(repositoryID: UUID, branch: String?) async throws -> (branch: String, entries: [RepoTreeEntry])
    func fetchFileContent(repositoryID: UUID, branch: String?, path: String) async throws -> String
    func fetchBranches(repositoryID: UUID) async throws -> [RepoBranchInfo]
    func fetchProjectMemory(repositoryID: UUID) async throws -> ProjectMemory?
    func saveProjectMemory(repositoryID: UUID, summary: String, architectureNotes: String?) async throws -> ProjectMemory
}

/// Contract for listing connected GitHub App repositories and instructions.
/// Phase 1 uses `MockRepositoryService`. Phase 2+ will sync via Supabase + GitHub App backend.
@MainActor
protocol RepositoryServiceProtocol: AnyObject {
    func fetchRepositories() async throws -> [RepositoryProject]
    func refreshRepositories() async throws -> [RepositoryProject]
    func updateDefaultProvider(repositoryID: UUID, provider: CodingProviderKind) async throws -> RepositoryProject
    func createProject(_ request: CreateNewProjectRequest) async throws -> CreateNewProjectResult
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
