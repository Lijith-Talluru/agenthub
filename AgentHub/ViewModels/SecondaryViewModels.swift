import Foundation
import Observation

@MainActor
@Observable
final class ProjectsViewModel {
    private let repositoryService: RepositoryStore
    private let taskService: TaskStore

    var repositories: [RepositoryProject] = []
    var searchText: String = ""
    var isRefreshing = false

    init(repositoryService: RepositoryStore, taskService: TaskStore) {
        self.repositoryService = repositoryService
        self.taskService = taskService
    }

    var filteredRepositories: [RepositoryProject] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return repositories }
        return repositories.filter {
            $0.fullName.lowercased().contains(query) || $0.framework.rawValue.lowercased().contains(query)
        }
    }

    func tasks(for repository: RepositoryProject) -> [AgentTask] {
        taskService.tasks
            .filter { $0.repositoryID == repository.id }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func load() async {
        repositories = (try? await repositoryService.fetchRepositories()) ?? []
    }

    func refresh() async {
        isRefreshing = true
        repositories = (try? await repositoryService.refreshRepositories()) ?? repositories
        isRefreshing = false
    }
}

@MainActor
@Observable
final class AgentsViewModel {
    private let registry: CodingProviderRegistryProtocol
    private let taskService: TaskStore

    var providers: [CodingProviderProfile] = []

    init(registry: CodingProviderRegistryProtocol, taskService: TaskStore) {
        self.registry = registry
        self.taskService = taskService
        self.providers = registry.availableProviders()
    }

    func taskCount(for kind: CodingProviderKind) -> Int {
        taskService.tasks.filter { $0.providerKind == kind }.count
    }
}

@MainActor
@Observable
final class PreviewBrowserViewModel {
    private let taskService: TaskStore
    private let previewService: PreviewServiceProtocol
    let taskID: UUID

    var isLiveWebMode: Bool = false
    var copiedURL: Bool = false

    init(taskService: TaskStore, previewService: PreviewServiceProtocol, taskID: UUID) {
        self.taskService = taskService
        self.previewService = previewService
        self.taskID = taskID
    }

    var task: AgentTask? {
        taskService.tasks.first(where: { $0.id == taskID })
    }

    var preview: PreviewDeployment? {
        task?.preview
    }

    var isValidCloudURL: Bool {
        previewService.validatePreviewURL(preview?.url)
    }
}

@MainActor
@Observable
final class SettingsViewModel {
    private let environment: AppEnvironment
    var statusBannerMessage: String?
    var authErrorMessage: String?
    var authEmail: String = ""
    var authPassword: String = ""
    var isBusy: Bool = false

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    var environmentRef: AppEnvironment {
        environment
    }

    var settings: BackendReadinessSettings {
        get { environment.settings }
        set { environment.settings = newValue }
    }

    var isLiveSupabaseActive: Bool {
        environment.isLiveSupabaseActive
    }

    var signedInEmail: String? {
        environment.supabaseClient.currentSession?.email
    }

    func signIn() async {
        isBusy = true
        authErrorMessage = nil
        statusBannerMessage = nil
        defer { isBusy = false }
        do {
            let session = try await environment.supabaseClient.signIn(email: authEmail, password: authPassword)
            authPassword = ""
            _ = try? await environment.repositoryService.fetchRepositories()
            _ = try? await environment.taskService.fetchTasks()
            await environment.aiUsageStore.refreshFromSupabase(client: environment.supabaseClient)
            statusBannerMessage = "Signed in as \(session.email ?? "Developer"). Live Supabase mode active."
        } catch {
            authErrorMessage = error.localizedDescription
        }
    }

    func signUp() async {
        isBusy = true
        authErrorMessage = nil
        statusBannerMessage = nil
        defer { isBusy = false }
        do {
            let session = try await environment.supabaseClient.signUp(email: authEmail, password: authPassword)
            authPassword = ""
            statusBannerMessage = "Account created for \(session.email ?? "Developer")."
        } catch {
            authErrorMessage = error.localizedDescription
        }
    }

    func signOutAndReset() async {
        await environment.supabaseClient.signOut()
        await environment.taskService.resetMockData()
        statusBannerMessage = "Signed out of Supabase and reset to Phase 1 mock mode."
    }

    func syncGitHubRepositories() async {
        isBusy = true
        authErrorMessage = nil
        defer { isBusy = false }
        do {
            let repos = try await environment.repositoryService.refreshRepositories()
            statusBannerMessage = "Synced \(repos.count) repositories."
        } catch {
            authErrorMessage = error.localizedDescription
        }
    }

    func resetMockData() async {
        await environment.taskService.resetMockData()
        statusBannerMessage = "Mock tasks and conversation histories have been reset."
    }
}
