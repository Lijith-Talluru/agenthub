import Foundation
import Observation

@MainActor
@Observable
final class DashboardViewModel {
    private let taskService: TaskStore
    private let repositoryService: RepositoryStore

    var repositories: [RepositoryProject] = []
    var isRefreshing = false

    init(taskService: TaskStore, repositoryService: RepositoryStore) {
        self.taskService = taskService
        self.repositoryService = repositoryService
    }

    var tasks: [AgentTask] {
        taskService.tasks.sorted { $0.updatedAt > $1.updatedAt }
    }

    var activeTasks: [AgentTask] {
        tasks.filter { $0.status.isActiveExecution }
    }

    var reviewRequiredTasks: [AgentTask] {
        tasks.filter { $0.status == .reviewRequired }
    }

    var activeCount: Int {
        tasks.filter { $0.status.isActiveExecution || $0.status == .reviewRequired }.count
    }

    var completedCount: Int {
        tasks.filter { $0.status == .completed || $0.status == .prCreated || $0.status == .approved }.count
    }

    var failedCount: Int {
        tasks.filter { $0.status == .failed }.count
    }

    var readyPreviewCount: Int {
        tasks.filter { $0.hasReadyPreview }.count
    }

    func load() async {
        _ = try? await taskService.fetchTasks()
        repositories = (try? await repositoryService.fetchRepositories()) ?? []
    }

    func refresh() async {
        isRefreshing = true
        _ = try? await taskService.fetchTasks()
        repositories = (try? await repositoryService.refreshRepositories()) ?? repositories
        isRefreshing = false
    }
}

@MainActor
@Observable
final class NewTaskViewModel {
    private let taskService: TaskStore
    private let repositoryService: RepositoryStore
    private let aiUsageStore: AIUsageStore?

    var repositories: [RepositoryProject] = []
    var selectedRepository: RepositoryProject?
    var selectedProvider: CodingProviderKind = .antigravitySDK
    var selectedModel: String = CodingProviderKind.antigravitySDK.defaultModel
    var selectedAntigravityAccountID: UUID?
    var selectedExecutionTarget: WorkerExecutionTarget = .githubActions
    var activeWorkspaceProfileID: UUID?
    var activeGitHubConnectionID: UUID?
    var baseBranch: String = "main"
    var promptText: String = ""
    var isSubmitting = false
    var errorMessage: String?
    private var hasManuallyChangedProvider = false

    let suggestedPrompts: [String] = [
        "Add dark-mode toggle with persistent localStorage state and unit tests",
        "Refactor checkout form validation and show inline field errors",
        "Build a responsive dashboard KPI bar with CSV export support"
    ]

    init(
        taskService: TaskStore,
        repositoryService: RepositoryStore,
        defaultProvider: CodingProviderKind = .antigravitySDK,
        aiUsageStore: AIUsageStore? = nil
    ) {
        self.taskService = taskService
        self.repositoryService = repositoryService
        self.aiUsageStore = aiUsageStore
        self.selectedProvider = defaultProvider.isSelectableForNewTasks ? defaultProvider : .antigravitySDK
        self.selectedModel = self.selectedProvider.defaultModel
    }

    func load(preselectedRepository: RepositoryProject? = nil) async {
        repositories = (try? await repositoryService.fetchRepositories()) ?? []
        if let preselectedRepository {
            selectRepository(preselectedRepository)
        } else if selectedRepository == nil, let first = repositories.first {
            selectRepository(first)
        }
    }

    func selectProvider(_ kind: CodingProviderKind) {
        guard kind.isSelectableForNewTasks else { return }
        hasManuallyChangedProvider = true
        selectedProvider = kind
        selectedModel = kind.defaultModel
    }

    func selectRepository(_ repo: RepositoryProject) {
        selectedRepository = repo
        baseBranch = repo.defaultBranch
        if !hasManuallyChangedProvider, repo.defaultProvider.isSelectableForNewTasks {
            selectedProvider = repo.defaultProvider
            selectedModel = repo.defaultProvider.defaultModel
        }
    }

    var canSubmit: Bool {
        selectedRepository != nil && !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSubmitting
    }

    func submit() async -> AgentTask? {
        guard let repo = selectedRepository else {
            errorMessage = "Please select a connected GitHub repository."
            return nil
        }
        let trimmed = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Please enter coding instructions."
            return nil
        }

        if let aiUsageStore {
            if !aiUsageStore.canStartNewTaskUnderBudget {
                errorMessage = "Monthly AI budget reached ($\(String(format: "%.2f", aiUsageStore.budget.monthlyLimitUSD))). Adjust Budget Settings to submit new tasks."
                return nil
            }
            let fallback = aiUsageStore.evaluateFallback(from: selectedProvider)
            if fallback.resolved != selectedProvider {
                selectedProvider = fallback.resolved
                selectedModel = fallback.resolved.defaultModel
            } else if let notice = fallback.notice {
                errorMessage = notice
                return nil
            }
        }

        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            let task = try await taskService.submitNewTask(
                NewTaskSubmission(
                    repository: repo,
                    providerKind: selectedProvider,
                    selectedModel: selectedModel,
                    prompt: trimmed,
                    baseBranch: baseBranch,
                    autoFallbackEnabled: aiUsageStore?.budget.autoFallbackEnabled ?? false,
                    workspaceProfileID: activeWorkspaceProfileID,
                    antigravityAccountID: selectedProvider == .antigravitySDK ? selectedAntigravityAccountID : nil,
                    githubConnectionID: selectedRepository?.githubConnectionID ?? activeGitHubConnectionID,
                    executionTarget: selectedExecutionTarget
                )
            )
            promptText = ""
            return task
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}

@MainActor
@Observable
final class TaskHistoryViewModel {
    private let taskService: TaskStore

    var searchQuery: String = ""
    var selectedStatusFilter: TaskStatus? = nil
    var selectedRepositoryName: String? = nil

    init(taskService: TaskStore) {
        self.taskService = taskService
    }

    var allTasks: [AgentTask] {
        taskService.tasks.sorted { $0.updatedAt > $1.updatedAt }
    }

    var repositoryNames: [String] {
        Array(Set(allTasks.map(\.repositoryName))).sorted()
    }

    var filteredTasks: [AgentTask] {
        allTasks.filter { task in
            let matchesStatus = selectedStatusFilter == nil || task.status == selectedStatusFilter
            let matchesRepo = selectedRepositoryName == nil || task.repositoryName == selectedRepositoryName
            let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchesSearch = query.isEmpty
                || task.title.lowercased().contains(query)
                || task.repositoryName.lowercased().contains(query)
                || task.featureBranch.lowercased().contains(query)
            return matchesStatus && matchesRepo && matchesSearch
        }
    }
}

@MainActor
@Observable
final class TaskDetailViewModel {
    private let taskService: TaskStore
    let taskID: UUID

    var revisionInputText: String = ""
    var isShowingRevisionComposer = false
    var isShowingPRSheet = false
    var prTitleDraft: String = ""
    var prBodyDraft: String = ""
    var isPerformingAction = false
    var actionError: String?

    init(taskService: TaskStore, taskID: UUID) {
        self.taskService = taskService
        self.taskID = taskID
    }

    var task: AgentTask? {
        taskService.tasks.first(where: { $0.id == taskID })
    }

    func refreshTask() async {
        _ = try? await taskService.fetchTask(id: taskID)
    }

    func sendRevisionFeedback() async {
        let feedback = revisionInputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !feedback.isEmpty else { return }
        isPerformingAction = true
        actionError = nil
        defer { isPerformingAction = false }

        do {
            _ = try await taskService.requestChanges(taskID: taskID, feedback: feedback)
            revisionInputText = ""
            isShowingRevisionComposer = false
        } catch {
            actionError = error.localizedDescription
        }
    }

    func approveVersion() async {
        isPerformingAction = true
        actionError = nil
        defer { isPerformingAction = false }
        do {
            _ = try await taskService.approveVersion(taskID: taskID)
        } catch {
            actionError = error.localizedDescription
        }
    }

    func approveAndPush() async {
        isPerformingAction = true
        actionError = nil
        defer { isPerformingAction = false }
        do {
            let updated = try await taskService.approveAndPush(taskID: taskID)
            prTitleDraft = updated.title
            prBodyDraft = "Summary of SparkFlow changes on `\(updated.featureBranch)` across \(updated.changedFiles.count) files (Revision #\(updated.revisionCount))."
        } catch {
            actionError = error.localizedDescription
        }
    }

    func createPullRequest() async {
        isPerformingAction = true
        actionError = nil
        defer { isPerformingAction = false }
        do {
            _ = try await taskService.createPullRequest(
                taskID: taskID,
                title: prTitleDraft.isEmpty ? (task?.title ?? "SparkFlow Update") : prTitleDraft,
                body: prBodyDraft
            )
            isShowingPRSheet = false
        } catch {
            actionError = error.localizedDescription
        }
    }

    func cancelTask() async {
        isPerformingAction = true
        actionError = nil
        defer { isPerformingAction = false }
        do {
            _ = try await taskService.cancelTask(taskID: taskID)
        } catch {
            actionError = error.localizedDescription
        }
    }

    func retryTask() async {
        isPerformingAction = true
        actionError = nil
        defer { isPerformingAction = false }
        do {
            _ = try await taskService.retryTask(taskID: taskID)
        } catch {
            actionError = error.localizedDescription
        }
    }

    func rollbackTask() async {
        isPerformingAction = true
        actionError = nil
        defer { isPerformingAction = false }
        do {
            _ = try await taskService.rollbackTask(taskID: taskID)
        } catch {
            actionError = error.localizedDescription
        }
    }

    func answerQuestion(questionID: UUID?, reply: String) async {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isPerformingAction = true
        actionError = nil
        defer { isPerformingAction = false }
        do {
            _ = try await taskService.answerQuestion(taskID: taskID, questionID: questionID, reply: trimmed)
        } catch {
            actionError = error.localizedDescription
        }
    }
}
