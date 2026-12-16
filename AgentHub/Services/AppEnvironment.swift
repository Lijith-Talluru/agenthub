import Foundation
import Observation

enum RootTab: CaseIterable, Hashable {
    case home
    case projects
    case voice
    case settings
}

enum RemoteOverlayRoute: Identifiable, Hashable {
    case sendPrompt
    case approvals
    case activity
    case files
    case usage

    var id: Self { self }
}

/// Unified observable task coordinator that delegates to `MockTaskService` in Phase 1 simulation
/// or `SupabaseTaskService` when Supabase is configured and the user is authenticated.
@MainActor
@Observable
final class TaskStore: TaskServiceProtocol {
    private let mockService: MockTaskService
    private let liveService: SupabaseTaskService
    private let isLiveProvider: () -> Bool

    private(set) var tasks: [AgentTask] {
        didSet { onTasksSynced?(tasks) }
    }
    @ObservationIgnored var onTasksSynced: (([AgentTask]) -> Void)?

    init(
        mockService: MockTaskService,
        liveService: SupabaseTaskService,
        isLiveProvider: @escaping () -> Bool
    ) {
        self.mockService = mockService
        self.liveService = liveService
        self.isLiveProvider = isLiveProvider
        self.tasks = mockService.tasks

        mockService.onTasksChanged = { [weak self] updated in
            guard let self, !self.isLiveProvider() else { return }
            self.tasks = updated
        }
    }

    private var activeService: any TaskServiceProtocol {
        isLiveProvider() ? liveService : mockService
    }

    func fetchTasks() async throws -> [AgentTask] {
        let fetched = try await activeService.fetchTasks()
        tasks = fetched
        return fetched
    }

    func fetchTask(id: UUID) async throws -> AgentTask? {
        let fetched = try await activeService.fetchTask(id: id)
        if let fetched {
            upsertLocalCache(fetched)
        }
        return fetched
    }

    func submitNewTask(_ submission: NewTaskSubmission) async throws -> AgentTask {
        let created = try await activeService.submitNewTask(submission)
        upsertLocalCache(created)
        return created
    }

    func requestChanges(taskID: UUID, feedback: String) async throws -> AgentTask {
        let updated = try await activeService.requestChanges(taskID: taskID, feedback: feedback)
        upsertLocalCache(updated)
        return updated
    }

    func approveVersion(taskID: UUID) async throws -> AgentTask {
        let updated = try await activeService.approveVersion(taskID: taskID)
        upsertLocalCache(updated)
        return updated
    }

    func approveAndPush(taskID: UUID) async throws -> AgentTask {
        let updated = try await activeService.approveAndPush(taskID: taskID)
        upsertLocalCache(updated)
        return updated
    }

    func createPullRequest(taskID: UUID, title: String, body: String) async throws -> AgentTask {
        let updated = try await activeService.createPullRequest(taskID: taskID, title: title, body: body)
        upsertLocalCache(updated)
        return updated
    }

    func cancelTask(taskID: UUID) async throws -> AgentTask {
        let updated = try await activeService.cancelTask(taskID: taskID)
        upsertLocalCache(updated)
        return updated
    }

    func retryTask(taskID: UUID) async throws -> AgentTask {
        let updated = try await activeService.retryTask(taskID: taskID)
        upsertLocalCache(updated)
        return updated
    }

    func rollbackTask(taskID: UUID) async throws -> AgentTask {
        let updated = try await activeService.rollbackTask(taskID: taskID)
        upsertLocalCache(updated)
        return updated
    }

    func answerQuestion(taskID: UUID, questionID: UUID?, reply: String) async throws -> AgentTask {
        let updated = try await activeService.answerQuestion(taskID: taskID, questionID: questionID, reply: reply)
        upsertLocalCache(updated)
        return updated
    }

    func clearLocalCache() {
        tasks = []
    }

    func resetMockData() async {
        await mockService.resetMockData()
        if !isLiveProvider() {
            tasks = mockService.tasks
        }
    }

    private func upsertLocalCache(_ task: AgentTask) {
        if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[idx] = task
        } else {
            tasks.insert(task, at: 0)
        }
    }
}

@MainActor
@Observable
final class RepositoryStore: RepositoryServiceProtocol {
    private let mockService: MockRepositoryService
    private let liveService: SupabaseRepositoryService
    private let isLiveProvider: () -> Bool

    init(
        mockService: MockRepositoryService,
        liveService: SupabaseRepositoryService,
        isLiveProvider: @escaping () -> Bool
    ) {
        self.mockService = mockService
        self.liveService = liveService
        self.isLiveProvider = isLiveProvider
    }

    private var activeService: any RepositoryServiceProtocol {
        isLiveProvider() ? liveService : mockService
    }

    func fetchRepositories() async throws -> [RepositoryProject] {
        try await activeService.fetchRepositories()
    }

    func refreshRepositories() async throws -> [RepositoryProject] {
        try await activeService.refreshRepositories()
    }

    func updateDefaultProvider(repositoryID: UUID, provider: CodingProviderKind) async throws -> RepositoryProject {
        try await activeService.updateDefaultProvider(repositoryID: repositoryID, provider: provider)
    }

    func createProject(_ request: CreateNewProjectRequest) async throws -> CreateNewProjectResult {
        try await activeService.createProject(request)
    }
}

@MainActor
@Observable
final class PreviewStore: PreviewServiceProtocol {
    private let mockService: MockPreviewService
    private let liveService: SupabasePreviewService
    private let isLiveProvider: () -> Bool

    init(
        mockService: MockPreviewService,
        liveService: SupabasePreviewService,
        isLiveProvider: @escaping () -> Bool
    ) {
        self.mockService = mockService
        self.liveService = liveService
        self.isLiveProvider = isLiveProvider
    }

    private var activeService: any PreviewServiceProtocol {
        isLiveProvider() ? liveService : mockService
    }

    func validatePreviewURL(_ url: URL?) -> Bool {
        guard let url else { return false }
        return PreviewURLValidator.isValidCloudPreviewURL(url)
    }

    func fetchPreviewDeployment(for taskID: UUID) async throws -> PreviewDeployment? {
        try await activeService.fetchPreviewDeployment(for: taskID)
    }
}

@MainActor
@Observable
final class ProjectExplorerStore: ProjectExplorerServiceProtocol {
    private let mockService: MockProjectExplorerService
    private let liveService: SupabaseProjectExplorerService
    private let isLiveProvider: () -> Bool

    init(
        mockService: MockProjectExplorerService,
        liveService: SupabaseProjectExplorerService,
        isLiveProvider: @escaping () -> Bool
    ) {
        self.mockService = mockService
        self.liveService = liveService
        self.isLiveProvider = isLiveProvider
    }

    private var activeService: any ProjectExplorerServiceProtocol {
        isLiveProvider() ? liveService : mockService
    }

    func fetchTree(repositoryID: UUID, branch: String?) async throws -> (branch: String, entries: [RepoTreeEntry]) {
        try await activeService.fetchTree(repositoryID: repositoryID, branch: branch)
    }

    func fetchFileContent(repositoryID: UUID, branch: String?, path: String) async throws -> String {
        try await activeService.fetchFileContent(repositoryID: repositoryID, branch: branch, path: path)
    }

    func fetchBranches(repositoryID: UUID) async throws -> [RepoBranchInfo] {
        try await activeService.fetchBranches(repositoryID: repositoryID)
    }

    func fetchProjectMemory(repositoryID: UUID) async throws -> ProjectMemory? {
        try await activeService.fetchProjectMemory(repositoryID: repositoryID)
    }

    func saveProjectMemory(repositoryID: UUID, summary: String, architectureNotes: String?) async throws -> ProjectMemory {
        try await activeService.saveProjectMemory(
            repositoryID: repositoryID,
            summary: summary,
            architectureNotes: architectureNotes
        )
    }
}

@MainActor
@Observable
final class AppEnvironment {
    private static let settingsDefaultsKey = "agenthub.backend_settings.v1"

    let supabaseClient: SupabaseHTTPClient
    let realtimeSubscriber: SupabaseRealtimeSubscriber
    let workspaceStore: WorkspaceStore
    let remoteControlStore: RemoteControlStore
    let mockTaskService: MockTaskService
    let mockRepositoryService: MockRepositoryService
    let taskService: TaskStore
    let repositoryService: RepositoryStore
    let providerRegistry: CodingProviderRegistryProtocol
    let previewService: PreviewStore
    let explorerService: ProjectExplorerStore
    let aiUsageStore: AIUsageStore
    let notificationStore: NotificationCenterStore
    let notificationManager: AgentHubNotificationManager
    #if canImport(ActivityKit)
    private let liveActivityCoordinator = LiveActivityCoordinator()
    #endif

    var settings: BackendReadinessSettings {
        didSet {
            supabaseClient.projectURLString = settings.supabaseProjectURL
            supabaseClient.publishableKey = settings.supabaseAnonKeyPlaceholder
            Self.saveSettings(settings)
        }
    }

    var selectedTab: RootTab = .home
    var selectedWorkspaceID: UUID?
    var selectedTaskIDForNavigation: UUID?
    var highlightedPermissionID: UUID?
    var presentedOverlayRoute: RemoteOverlayRoute? = nil
    var workspaceControlDestinationID: UUID? = nil
    var repositories: [RepositoryProject] = []
    var preselectedRepositoryForNewTask: RepositoryProject?
    var isPresentingNewTaskModal: Bool = false
    var isPresentingProfileSwitcher: Bool = false
    var hiddenDockScreens: Set<String> = []
    var isBottomDockHidden: Bool { !hiddenDockScreens.isEmpty }
    var activeDeepLink: AgentHubDeepLink? = nil

    private var lastWorkspaceReloadAt: Date?
    private var realtimeControlDebounce: Task<Void, Never>?
    private var realtimeNotifDebounce: Task<Void, Never>?
    private var realtimeAccountDebounce: Task<Void, Never>?
    private var realtimeWorkspaceDebounce: Task<Void, Never>?
    private var realtimeTaskDebounce: Task<Void, Never>?

    var isLiveSupabaseActive: Bool {
        settings.isSupabaseConfigured && supabaseClient.currentSession != nil
    }

    init(
        mockTaskService: MockTaskService? = nil,
        mockRepositoryService: MockRepositoryService? = nil,
        providerRegistry: CodingProviderRegistryProtocol? = nil,
        settings: BackendReadinessSettings? = nil,
        supabaseClient: SupabaseHTTPClient? = nil,
        aiUsageStore: AIUsageStore? = nil,
        notificationStore: NotificationCenterStore? = nil
    ) {
        let resolvedMockTaskService = mockTaskService ?? MockTaskService(initialTasks: [])
        let resolvedMockRepositoryService = mockRepositoryService ?? MockRepositoryService(repositories: [])
        let resolvedProviderRegistry = providerRegistry ?? MockCodingProviderRegistry()
        let resolvedSettings = settings ?? Self.loadSavedSettings()
        let resolvedSupabaseClient = supabaseClient ?? SupabaseHTTPClient()
        let resolvedAIUsageStore = aiUsageStore ?? AIUsageStore()
        let resolvedNotificationStore = notificationStore ?? NotificationCenterStore()
        let resolvedRealtime = SupabaseRealtimeSubscriber()

        self.mockTaskService = resolvedMockTaskService
        self.mockRepositoryService = resolvedMockRepositoryService
        self.providerRegistry = resolvedProviderRegistry
        self.settings = resolvedSettings
        self.supabaseClient = resolvedSupabaseClient
        self.realtimeSubscriber = resolvedRealtime
        self.aiUsageStore = resolvedAIUsageStore
        self.notificationStore = resolvedNotificationStore
        self.notificationManager = AgentHubNotificationManager()
        self.supabaseClient.projectURLString = resolvedSettings.supabaseProjectURL
        self.supabaseClient.publishableKey = resolvedSettings.supabaseAnonKeyPlaceholder

        var liveCheck: () -> Bool = { false }
        let wsStore = WorkspaceStore(client: resolvedSupabaseClient, isLiveProvider: { liveCheck() })
        self.workspaceStore = wsStore
        let rcStore = RemoteControlStore(client: resolvedSupabaseClient, isLiveProvider: { liveCheck() })
        self.remoteControlStore = rcStore

        let activeProfileLookup: () -> UUID? = { [weak wsStore] in
            wsStore?.activeProfile?.id
        }

        let liveTasks = SupabaseTaskService(client: resolvedSupabaseClient, activeProfileID: activeProfileLookup)
        let liveRepos = SupabaseRepositoryService(client: resolvedSupabaseClient, activeProfileID: activeProfileLookup)
        let livePreviews = SupabasePreviewService(client: resolvedSupabaseClient)
        let liveExplorer = SupabaseProjectExplorerService(client: resolvedSupabaseClient, activeProfileID: activeProfileLookup)

        let store = TaskStore(mockService: resolvedMockTaskService, liveService: liveTasks, isLiveProvider: { liveCheck() })
        let repoStore = RepositoryStore(mockService: resolvedMockRepositoryService, liveService: liveRepos, isLiveProvider: { liveCheck() })
        let prevStore = PreviewStore(
            mockService: MockPreviewService(taskService: resolvedMockTaskService),
            liveService: livePreviews,
            isLiveProvider: { liveCheck() }
        )
        let expStore = ProjectExplorerStore(
            mockService: MockProjectExplorerService(),
            liveService: liveExplorer,
            isLiveProvider: { liveCheck() }
        )

        self.taskService = store
        self.repositoryService = repoStore
        self.previewService = prevStore
        self.explorerService = expStore

        liveCheck = { [weak self] in
            self?.isLiveSupabaseActive ?? false
        }

        store.onTasksSynced = { [weak self] updatedTasks in
            self?.syncSharedSnapshots(for: updatedTasks)
        }
        self.notificationManager.configure(environment: self)
        self.syncSharedSnapshots(for: store.tasks)
    }

    func selectWorkspaceProfile(_ profile: WorkspaceProfile) async {
        // Clear previous profile's cached state before loading new workspace
        taskService.clearLocalCache()
        notificationStore.clearEvents()
        aiUsageStore.resetToUnavailable()

        await workspaceStore.selectProfile(profile)
        await reloadActiveWorkspaceData()
        await connectRealtime()
    }

    func reloadIfStale(minInterval: TimeInterval = 8) async {
        if let lastWorkspaceReloadAt, Date().timeIntervalSince(lastWorkspaceReloadAt) < minInterval {
            return
        }
        await reloadActiveWorkspaceData()
    }

    func reloadActiveWorkspaceData() async {
        guard isLiveSupabaseActive, let profileID = workspaceStore.activeProfile?.id else { return }
        lastWorkspaceReloadAt = Date()
        async let accountsRefresh: Void = workspaceStore.loadAccountsForActiveProfile()
        async let reposFetch: [RepositoryProject]? = try? repositoryService.fetchRepositories()
        async let tasksFetch: [AgentTask]? = try? taskService.fetchTasks()
        async let remoteRefresh: Void = remoteControlStore.refresh(profileID: profileID)
        async let usageRefresh: Void = aiUsageStore.refreshFromSupabase(client: supabaseClient, profileID: profileID)
        async let notifRefresh: Void = notificationStore.refreshFromSupabase(client: supabaseClient, profileID: profileID)
        let (_, fetchedRepos, fetchedTasks, _, _, _) = await (accountsRefresh, reposFetch, tasksFetch, remoteRefresh, usageRefresh, notifRefresh)
        if let fetchedRepos {
            repositories = fetchedRepos
        }
        aiUsageStore.syncWorkerUsage(from: workspaceStore.allWorkers)
        if let activeID = selectedTaskIDForNavigation ?? fetchedTasks?.first?.id {
            _ = try? await taskService.fetchTask(id: activeID)
        }
    }

    func connectRealtime() async {
        guard isLiveSupabaseActive else {
            realtimeSubscriber.disconnect()
            return
        }
        await realtimeSubscriber.connect(client: supabaseClient) { [weak self] table in
            Task { @MainActor [weak self] in
                self?.scheduleDebouncedRealtimeRefresh(for: table)
            }
        }
    }

    private func scheduleDebouncedRealtimeRefresh(for table: String) {
        let profileID = workspaceStore.activeProfile?.id
        switch table {
        case "permission_requests", "prompt_queue":
            realtimeControlDebounce?.cancel()
            realtimeControlDebounce = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard let self, !Task.isCancelled else { return }
                await self.remoteControlStore.refresh(profileID: profileID)
            }
        case "notifications":
            realtimeNotifDebounce?.cancel()
            realtimeNotifDebounce = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard let self, !Task.isCancelled else { return }
                await self.notificationStore.refreshFromSupabase(client: self.supabaseClient, profileID: profileID)
            }
        case "antigravity_accounts", "cloud_workers":
            realtimeAccountDebounce?.cancel()
            realtimeAccountDebounce = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(650))
                guard let self, !Task.isCancelled else { return }
                await self.workspaceStore.loadAccountsForActiveProfile()
                self.aiUsageStore.syncWorkerUsage(from: self.workspaceStore.allWorkers)
            }
        case "cloud_workspaces", "local_clone_requests", "companion_sync_events":
            realtimeWorkspaceDebounce?.cancel()
            realtimeWorkspaceDebounce = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(750))
                guard let self, !Task.isCancelled else { return }
                await self.workspaceStore.loadCompanionStateForActiveProfile()
            }
        default:
            realtimeTaskDebounce?.cancel()
            realtimeTaskDebounce = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(550))
                guard let self, !Task.isCancelled else { return }
                _ = try? await self.taskService.fetchTasks()
                await self.remoteControlStore.refresh(profileID: profileID)
                if let navID = self.selectedTaskIDForNavigation ?? self.taskService.tasks.first?.id {
                    _ = try? await self.taskService.fetchTask(id: navID)
                }
            }
        }
    }

    func signOutAll() async {
        realtimeSubscriber.disconnect()
        await supabaseClient.signOut()
        workspaceStore.clearActiveWorkspaceState()
        remoteControlStore.clearLocalState()
        taskService.clearLocalCache()
        repositories = []
        notificationStore.clearEvents()
        aiUsageStore.resetToUnavailable()
        selectedTaskIDForNavigation = nil
        highlightedPermissionID = nil
        selectedWorkspaceID = nil
        selectedTab = .home
    }

    private static func loadSavedSettings() -> BackendReadinessSettings {
        if let data = UserDefaults.standard.data(forKey: settingsDefaultsKey),
           var decoded = try? JSONDecoder().decode(BackendReadinessSettings.self, from: data) {
            if !decoded.isSupabaseConfigured {
                applyBundleConfigIfPresent(to: &decoded)
            }
            return decoded
        }
        var fresh = BackendReadinessSettings.default
        applyBundleConfigIfPresent(to: &fresh)
        return fresh
    }

    private static func applyBundleConfigIfPresent(to settings: inout BackendReadinessSettings) {
        if let rawURL = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
           !rawURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let rawKey = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String,
           !rawKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            settings.supabaseProjectURL = rawURL
            settings.supabaseAnonKeyPlaceholder = rawKey
        }
    }

    private static func saveSettings(_ settings: BackendReadinessSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsDefaultsKey)
        }
    }

    func syncSharedSnapshots(for tasks: [AgentTask]) {
        let snapshot = WidgetSnapshotFactory.buildSnapshot(tasks: tasks, usageStore: aiUsageStore, state: .ready)
        AppGroupSnapshotStore.save(snapshot)
        #if canImport(ActivityKit)
        Task { @MainActor in
            await liveActivityCoordinator.sync(tasks: tasks)
        }
        #endif
    }

    func startNewTask(for repository: RepositoryProject? = nil) {
        preselectedRepositoryForNewTask = repository
        isPresentingNewTaskModal = true
    }

    func openTask(_ taskID: UUID) {
        selectedTaskIDForNavigation = taskID
        presentedOverlayRoute = .activity
    }

    func openWorkspaceRoute(workspaceID: UUID?, taskID: UUID?, permissionID: UUID?, windowID: String?) {
        if let workspaceID {
            selectedWorkspaceID = workspaceID
        } else if let windowID,
                  let match = workspaceStore.cloudWorkspaces.first(where: { $0.shortWindowID == windowID }) {
            selectedWorkspaceID = match.id
        } else if let taskID,
                  let task = taskService.tasks.first(where: { $0.id == taskID }),
                  let wsID = task.localWorkspaceID {
            selectedWorkspaceID = wsID
        }

        if let taskID {
            selectedTaskIDForNavigation = taskID
        }
        highlightedPermissionID = permissionID

        if permissionID != nil {
            presentedOverlayRoute = .approvals
        } else if let wsID = selectedWorkspaceID {
            presentedOverlayRoute = nil
            selectedTab = .projects
            workspaceControlDestinationID = wsID
        } else if taskID != nil {
            presentedOverlayRoute = .activity
        } else {
            selectedTab = .home
        }
    }

    func handleDeepLink(_ url: URL) {
        guard let link = AgentHubDeepLink.parse(url: url) else { return }
        switch link {
        case .home:
            presentedOverlayRoute = nil
            selectedTab = .home
        case .task(let id):
            openTask(id)
        case .approval(let id):
            highlightedPermissionID = id
            presentedOverlayRoute = .approvals
        case .pendingApprovals:
            presentedOverlayRoute = .approvals
        case .workspaceRoute(let workspaceID, let taskID, let permissionID, let windowID):
            openWorkspaceRoute(workspaceID: workspaceID, taskID: taskID, permissionID: permissionID, windowID: windowID)
        case .aiUsage, .providerManagement, .budgetSettings:
            presentedOverlayRoute = .usage
        case .settings:
            presentedOverlayRoute = nil
            selectedTab = .settings
        default:
            selectedTab = .home
            activeDeepLink = link
        }
    }
}
