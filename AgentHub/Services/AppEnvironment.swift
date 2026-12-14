import Foundation
import Observation

enum RootTab: Hashable {
    case dashboard
    case history
    case agents
    case projects
    case settings
}

@MainActor
@Observable
final class AppEnvironment {
    let taskService: MockTaskService
    let repositoryService: MockRepositoryService
    let providerRegistry: CodingProviderRegistryProtocol
    let previewService: PreviewServiceProtocol

    var settings: BackendReadinessSettings
    var selectedTab: RootTab = .dashboard
    var selectedTaskIDForNavigation: UUID?
    var preselectedRepositoryForNewTask: RepositoryProject?
    var isPresentingNewTaskModal: Bool = false

    init(
        taskService: MockTaskService = MockTaskService(),
        repositoryService: MockRepositoryService = MockRepositoryService(),
        providerRegistry: CodingProviderRegistryProtocol = MockCodingProviderRegistry(),
        previewService: PreviewServiceProtocol? = nil,
        settings: BackendReadinessSettings = .default
    ) {
        self.taskService = taskService
        self.repositoryService = repositoryService
        self.providerRegistry = providerRegistry
        self.previewService = previewService ?? MockPreviewService(taskService: taskService)
        self.settings = settings
    }

    func startNewTask(for repository: RepositoryProject? = nil) {
        preselectedRepositoryForNewTask = repository
        isPresentingNewTaskModal = true
    }

    func openTask(_ taskID: UUID) {
        selectedTaskIDForNavigation = taskID
        selectedTab = .history
    }
}
