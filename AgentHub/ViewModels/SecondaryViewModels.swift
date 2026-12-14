import Foundation
import Observation

@MainActor
@Observable
final class ProjectsViewModel {
    private let repositoryService: MockRepositoryService
    private let taskService: MockTaskService

    var repositories: [RepositoryProject] = []
    var searchText: String = ""
    var isRefreshing = false

    init(repositoryService: MockRepositoryService, taskService: MockTaskService) {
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
    private let taskService: MockTaskService

    var providers: [CodingProviderProfile] = []

    init(registry: CodingProviderRegistryProtocol, taskService: MockTaskService) {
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
    private let taskService: MockTaskService
    private let previewService: PreviewServiceProtocol
    let taskID: UUID

    var isLiveWebMode: Bool = false
    var copiedURL: Bool = false

    init(taskService: MockTaskService, previewService: PreviewServiceProtocol, taskID: UUID) {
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

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    var settings: BackendReadinessSettings {
        get { environment.settings }
        set { environment.settings = newValue }
    }

    func resetMockData() async {
        await environment.taskService.resetMockData()
        statusBannerMessage = "Mock tasks and conversation histories have been reset."
    }
}
