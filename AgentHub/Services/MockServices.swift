import Foundation
import Observation

@MainActor
@Observable
final class MockTaskService: TaskServiceProtocol {
    private(set) var tasks: [AgentTask] {
        didSet { onTasksChanged?(tasks) }
    }
    @ObservationIgnored var onTasksChanged: (([AgentTask]) -> Void)?
    @ObservationIgnored private var simulationJobs: [UUID: Task<Void, Never>] = [:]

    init(initialTasks: [AgentTask] = MockDataFactory.makeInitialTasks()) {
        self.tasks = initialTasks
    }

    func fetchTasks() async throws -> [AgentTask] {
        tasks.sorted { $0.updatedAt > $1.updatedAt }
    }

    func fetchTask(id: UUID) async throws -> AgentTask? {
        tasks.first(where: { $0.id == id })
    }

    func submitNewTask(_ submission: NewTaskSubmission) async throws -> AgentTask {
        let now = Date()
        let slug = Self.slugify(submission.prompt)
        let shortID = String(UUID().uuidString.prefix(4)).lowercased()
        let taskID = UUID()
        let nextNumber = (tasks.map(\.displayNumber).max() ?? 1042) + 1

        let task = AgentTask(
            id: taskID,
            displayNumber: nextNumber,
            title: Self.summarizeTitle(from: submission.prompt),
            repositoryID: submission.repository?.id ?? submission.localWorkspace?.id ?? UUID(),
            repositoryName: submission.targetDisplayName,
            baseBranch: submission.baseBranch,
            featureBranch: "agenthub/\(slug)-\(shortID)",
            providerKind: submission.providerKind,
            selectedModel: submission.selectedModel,
            status: .queued,
            progress: 0.08,
            revisionCount: 1,
            createdAt: now,
            updatedAt: now,
            messages: [
                ConversationMessage(
                    sender: .user,
                    authorLabel: "You",
                    text: submission.prompt,
                    timestamp: now,
                    revisionTag: 1
                ),
                ConversationMessage(
                    sender: .system,
                    authorLabel: "AgentHub Queue (Mock)",
                    text: "Queued locally in Phase 1 simulation. In Phase 2+, this dispatches a cloud worker without needing your laptop.",
                    timestamp: now
                )
            ],
            logs: [
                ExecutionLogEntry(timestamp: now, stage: .queued, severity: .info, message: "Queued task for \(submission.targetDisplayName) using \(submission.providerKind.providerClassName)")
            ],
            changedFiles: [],
            testSummary: nil,
            preview: nil
        )

        tasks.insert(task, at: 0)
        startSimulatedExecution(for: taskID, framework: submission.repository?.framework ?? .nextjs, isRevision: false)
        return task
    }

    func requestChanges(taskID: UUID, feedback: String) async throws -> AgentTask {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw MockServiceError.taskNotFound
        }

        let trimmed = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MockServiceError.invalidInput("Please describe the changes you want.")
        }

        let now = Date()
        let nextRevision = tasks[index].revisionCount + 1
        tasks[index].revisionCount = nextRevision
        tasks[index].status = .revisionRequested
        tasks[index].progress = 0.25
        tasks[index].updatedAt = now
        tasks[index].messages.append(
            ConversationMessage(
                sender: .user,
                authorLabel: "You",
                text: trimmed,
                timestamp: now,
                revisionTag: nextRevision
            )
        )
        tasks[index].logs.append(
            ExecutionLogEntry(
                timestamp: now,
                stage: .revisionRequested,
                severity: .step,
                message: "Revision #\(nextRevision) requested on branch \(tasks[index].featureBranch)"
            )
        )

        let framework = tasks[index].preview?.framework ?? .nextjs
        startSimulatedExecution(for: taskID, framework: framework, isRevision: true)
        return tasks[index]
    }

    func approveVersion(taskID: UUID) async throws -> AgentTask {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw MockServiceError.taskNotFound
        }
        let now = Date()
        tasks[index].status = .approved
        tasks[index].progress = 0.85
        tasks[index].updatedAt = now
        tasks[index].logs.append(
            ExecutionLogEntry(
                timestamp: now,
                stage: .approved,
                severity: .success,
                message: "User approved version (Revision #\(tasks[index].revisionCount)). Ready to commit & push to \(tasks[index].featureBranch)."
            )
        )
        return tasks[index]
    }

    func approveAndPush(taskID: UUID) async throws -> AgentTask {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw MockServiceError.taskNotFound
        }
        let now = Date()
        let sha = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(7)).lowercased()
        tasks[index].status = .pushing
        tasks[index].progress = 0.92
        tasks[index].commitSHA = sha
        tasks[index].updatedAt = now
        tasks[index].logs.append(
            ExecutionLogEntry(
                timestamp: now,
                stage: .pushing,
                severity: .step,
                message: "Committed and pushed \(sha) to feature branch \(tasks[index].featureBranch). Main branch untouched."
            )
        )
        return tasks[index]
    }

    func createPullRequest(taskID: UUID, title: String, body: String) async throws -> AgentTask {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw MockServiceError.taskNotFound
        }
        let now = Date()
        let prNumber = Int.random(in: 145...299)
        let repo = tasks[index].repositoryName
        let prURL = URL(string: "https://github.com/\(repo)/pull/\(prNumber)")

        tasks[index].pullRequestNumber = prNumber
        tasks[index].pullRequestURL = prURL
        tasks[index].status = .prCreated
        tasks[index].logs.append(
            ExecutionLogEntry(
                timestamp: now,
                stage: .prCreated,
                severity: .success,
                message: "Opened GitHub Pull Request #\(prNumber): \(title)"
            )
        )

        tasks[index].status = .completed
        tasks[index].progress = 1.0
        tasks[index].updatedAt = now
        tasks[index].messages.append(
            ConversationMessage(
                sender: .system,
                authorLabel: "GitHub (Mock)",
                text: "Pull Request #\(prNumber) created against \(tasks[index].baseBranch). Merge requires explicit user approval on GitHub.",
                timestamp: now
            )
        )
        return tasks[index]
    }

    func cancelTask(taskID: UUID) async throws -> AgentTask {
        simulationJobs[taskID]?.cancel()
        simulationJobs[taskID] = nil

        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw MockServiceError.taskNotFound
        }
        let now = Date()
        tasks[index].status = .cancelled
        tasks[index].updatedAt = now
        tasks[index].logs.append(
            ExecutionLogEntry(
                timestamp: now,
                stage: .cancelled,
                severity: .warning,
                message: "Task cancelled by user."
            )
        )
        return tasks[index]
    }

    func retryTask(taskID: UUID) async throws -> AgentTask {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw MockServiceError.taskNotFound
        }
        let now = Date()
        tasks[index].retryCount += 1
        tasks[index].errorMessage = nil
        tasks[index].status = .revisionRequested
        tasks[index].progress = 0.25
        tasks[index].updatedAt = now
        tasks[index].logs.append(
            ExecutionLogEntry(
                timestamp: now,
                stage: .revisionRequested,
                severity: .step,
                message: "Retrying task execution (attempt #\(tasks[index].retryCount)) from checkpoint: \(tasks[index].lastCheckpointStage ?? "CODING")."
            )
        )
        startSimulatedExecution(for: taskID, framework: tasks[index].preview?.framework ?? .nextjs, isRevision: true)
        return tasks[index]
    }

    func rollbackTask(taskID: UUID) async throws -> AgentTask {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw MockServiceError.taskNotFound
        }
        guard tasks[index].featureBranch != tasks[index].baseBranch,
              tasks[index].featureBranch != "main",
              tasks[index].featureBranch != "master" else {
            throw MockServiceError.invalidInput("Cannot rollback protected base branch.")
        }
        let now = Date()
        let revertSHA = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(7)).lowercased()
        tasks[index].rollbackCommitSHA = revertSHA
        tasks[index].commitSHA = revertSHA
        tasks[index].status = .reviewRequired
        tasks[index].updatedAt = now
        tasks[index].messages.append(
            ConversationMessage(
                sender: .system,
                authorLabel: "Rollback",
                text: "Reverted latest commit on feature branch `\(tasks[index].featureBranch)` (revert commit `\(revertSHA)`).",
                timestamp: now,
                revisionTag: tasks[index].revisionCount
            )
        )
        tasks[index].logs.append(
            ExecutionLogEntry(
                timestamp: now,
                stage: .reviewRequired,
                severity: .warning,
                message: "Safe rollback executed on \(tasks[index].featureBranch) -> \(revertSHA)."
            )
        )
        return tasks[index]
    }

    func answerQuestion(taskID: UUID, questionID: UUID?, reply: String) async throws -> AgentTask {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MockServiceError.invalidInput("Please provide a reply.")
        }
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw MockServiceError.taskNotFound
        }
        let now = Date()
        if let qIndex = tasks[index].pendingQuestions.firstIndex(where: { q in
            if let questionID { return q.id == questionID }
            return q.isPending
        }) {
            tasks[index].pendingQuestions[qIndex].status = "ANSWERED"
            tasks[index].pendingQuestions[qIndex].userReply = trimmed
            tasks[index].pendingQuestions[qIndex].answeredAt = now
        }
        tasks[index].messages.append(
            ConversationMessage(
                sender: .user,
                authorLabel: "You",
                text: trimmed,
                timestamp: now,
                revisionTag: tasks[index].revisionCount
            )
        )
        tasks[index].status = .revisionRequested
        tasks[index].updatedAt = now
        startSimulatedExecution(for: taskID, framework: tasks[index].preview?.framework ?? .nextjs, isRevision: true)
        return tasks[index]
    }

    func resetMockData() async {
        for job in simulationJobs.values {
            job.cancel()
        }
        simulationJobs.removeAll()
        tasks = MockDataFactory.makeInitialTasks()
    }

    // MARK: - Phase 1 Local Execution Simulator

    private func startSimulatedExecution(for taskID: UUID, framework: WebFrameworkKind, isRevision: Bool) {
        simulationJobs[taskID]?.cancel()
        simulationJobs[taskID] = Task { [weak self] in
            guard let self else { return }
            let stages: [(TaskStatus, Double, LogSeverity, String)] = isRevision
            ? [
                (.coding, 0.45, .step, "Applying requested modifications on existing feature branch"),
                (.testing, 0.62, .success, "Re-ran targeted unit & lint checks — all passed"),
                (.buildingPreview, 0.70, .step, "Publishing updated cloud HTTPS preview...")
            ]
            : [
                (.starting, 0.16, .step, "Starting simulated cloud worker container"),
                (.cloning, 0.28, .step, "Cloning repository and creating feature branch"),
                (.coding, 0.48, .info, "Inspecting files and applying code changes"),
                (.testing, 0.62, .success, "Lint, build, and automated tests passed"),
                (.buildingPreview, 0.70, .step, "Building and publishing HTTPS preview deployment")
            ]

            for (stage, progress, severity, message) in stages {
                try? await Task.sleep(for: .milliseconds(850))
                if Task.isCancelled { return }
                await MainActor.run {
                    self.updateTask(id: taskID) { task in
                        task.status = stage
                        task.progress = progress
                        task.updatedAt = Date()
                        task.logs.append(ExecutionLogEntry(stage: stage, severity: severity, message: message))
                    }
                }
            }

            try? await Task.sleep(for: .milliseconds(700))
            if Task.isCancelled { return }

            await MainActor.run {
                self.updateTask(id: taskID) { task in
                    let rev = task.revisionCount
                    let hostSlug = Self.slugify(task.repositoryName.replacingOccurrences(of: "/", with: "-"))
                    let previewURL = URL(string: "https://rev\(rev)-\(hostSlug).agenthub-preview.example.com")
                    let now = Date()

                    task.changedFiles = MockDataFactory.makeStorefrontChanges()
                    task.testSummary = TestRunSummary(
                        totalCount: 14,
                        passedCount: 14,
                        failedCount: 0,
                        lintPassed: true,
                        buildPassed: true,
                        command: "\(framework.defaultBuildCommand) && npm test",
                        durationSeconds: 9.6,
                        executedAt: now,
                        cases: [
                            TestCaseResult(suiteName: "GeneratedFeature.test", testName: "verifies requested UI and state updates", passed: true, durationMs: 39),
                            TestCaseResult(suiteName: "BuildCheck", testName: "production bundle compiles cleanly", passed: true, durationMs: 112)
                        ]
                    )
                    task.preview = PreviewDeployment(
                        url: previewURL,
                        status: .ready,
                        framework: framework,
                        buildCommand: framework.defaultBuildCommand,
                        startCommand: framework.defaultStartCommand,
                        revisionNumber: rev,
                        updatedAt: now,
                        buildLogExcerpt: [
                            "Detected \(framework.rawValue) project",
                            "Ran `\(framework.defaultBuildCommand)` successfully",
                            "Published preview to \(previewURL?.absoluteString ?? "")"
                        ],
                        mockPageTitle: "\(task.repositoryName) — Preview Rev \(rev)",
                        mockPageHighlights: [
                            "Branch: \(task.featureBranch)",
                            "Provider: \(task.providerKind.displayName)",
                            "Revision #\(rev) simulated preview surface"
                        ]
                    )
                    task.status = .reviewRequired
                    task.progress = 0.78
                    task.updatedAt = now
                    task.logs.append(
                        ExecutionLogEntry(
                            timestamp: now,
                            stage: .reviewRequired,
                            severity: .success,
                            message: "Preview ready at \(previewURL?.absoluteString ?? "https://preview.invalid"). Awaiting user feedback."
                        )
                    )
                    task.messages.append(
                        ConversationMessage(
                            sender: .agent,
                            authorLabel: task.providerKind.providerClassName,
                            text: AgentTask.reviewPromptMessage,
                            timestamp: now,
                            revisionTag: rev,
                            relatedPreviewURL: previewURL
                        )
                    )
                }
            }
        }
    }

    private func updateTask(id: UUID, mutate: (inout AgentTask) -> Void) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        mutate(&tasks[index])
    }

    private static func slugify(_ input: String) -> String {
        let lower = input.lowercased()
        let allowed = lower.map { $0.isLetter || $0.isNumber ? $0 : "-" }
        let collapsed = String(allowed)
            .split(separator: "-")
            .prefix(3)
            .joined(separator: "-")
        return collapsed.isEmpty ? "task" : collapsed
    }

    private static func summarizeTitle(from prompt: String) -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count <= 64 { return trimmed }
        return String(trimmed.prefix(61)) + "..."
    }
}

@MainActor
@Observable
final class MockRepositoryService: RepositoryServiceProtocol {
    private(set) var repositories: [RepositoryProject]

    init(repositories: [RepositoryProject] = MockDataFactory.makeRepositories()) {
        self.repositories = repositories
    }

    func fetchRepositories() async throws -> [RepositoryProject] {
        repositories
    }

    func refreshRepositories() async throws -> [RepositoryProject] {
        try? await Task.sleep(for: .milliseconds(450))
        return repositories
    }

    func updateDefaultProvider(repositoryID: UUID, provider: CodingProviderKind) async throws -> RepositoryProject {
        guard let idx = repositories.firstIndex(where: { $0.id == repositoryID }) else {
            throw MockServiceError.taskNotFound
        }
        repositories[idx].defaultProvider = provider
        return repositories[idx]
    }

    func createProject(_ request: CreateNewProjectRequest) async throws -> CreateNewProjectResult {
        let now = Date()
        let repo = RepositoryProject(
            id: UUID(),
            owner: request.organization?.isEmpty == false ? request.organization! : "developer",
            name: request.name,
            defaultBranch: "main",
            framework: .nextjs,
            isPrivate: request.isPrivate,
            instructionsFile: "AGENTHUB.md",
            lastSyncedAt: now,
            openTaskCount: 1,
            latestPreviewURL: nil,
            defaultProvider: .antigravitySDK,
            workspaceProfileID: request.workspaceProfileID,
            githubConnectionID: request.githubConnectionID
        )
        repositories.insert(repo, at: 0)
        let task = AgentTask(
            id: UUID(),
            displayNumber: 1099,
            title: "Initialize \(request.name) (\(request.technology))",
            repositoryID: repo.id,
            repositoryName: repo.fullName,
            baseBranch: "main",
            featureBranch: "agenthub/bootstrap",
            providerKind: .antigravitySDK,
            selectedModel: "antigravity-agent-sdk-v1",
            status: .queued,
            progress: 0.05,
            revisionCount: 1,
            createdAt: now,
            updatedAt: now,
            messages: [ConversationMessage(sender: .user, authorLabel: "You", text: request.initialPrompt, timestamp: now)],
            logs: [],
            changedFiles: [],
            workspaceProfileID: request.workspaceProfileID,
            antigravityAccountID: request.antigravityAccountID,
            githubConnectionID: request.githubConnectionID,
            executionTarget: request.executionTarget,
            authorizePush: request.authorizePush
        )
        return CreateNewProjectResult(repository: repo, task: task, dispatched: true, cloneRequestQueued: request.queueLocalClone)
    }
}

@MainActor
final class MockCodingProviderRegistry: CodingProviderRegistryProtocol {
    private let profiles: [CodingProviderProfile]

    init(profiles: [CodingProviderProfile] = MockDataFactory.makeProviderProfiles()) {
        self.profiles = profiles
    }

    func availableProviders() -> [CodingProviderProfile] {
        profiles
    }

    func profile(for kind: CodingProviderKind) -> CodingProviderProfile {
        profiles.first(where: { $0.kind == kind }) ?? profiles[0]
    }
}

@MainActor
final class MockPreviewService: PreviewServiceProtocol {
    private let taskService: MockTaskService

    init(taskService: MockTaskService) {
        self.taskService = taskService
    }

    func validatePreviewURL(_ url: URL?) -> Bool {
        guard let url else { return false }
        return PreviewURLValidator.isValidCloudPreviewURL(url)
    }

    func fetchPreviewDeployment(for taskID: UUID) async throws -> PreviewDeployment? {
        try await taskService.fetchTask(id: taskID)?.preview
    }
}

@MainActor
final class MockProjectExplorerService: ProjectExplorerServiceProtocol {
    private var memories: [UUID: ProjectMemory] = [:]

    func fetchTree(repositoryID: UUID, branch: String?) async throws -> (branch: String, entries: [RepoTreeEntry]) {
        let resolvedBranch = branch ?? "main"
        let sampleEntries = [
            RepoTreeEntry(path: "src", type: "tree"),
            RepoTreeEntry(path: "src/app", type: "tree"),
            RepoTreeEntry(path: "src/app/page.tsx", type: "blob", size: 1420),
            RepoTreeEntry(path: "src/components", type: "tree"),
            RepoTreeEntry(path: "src/components/LoginForm.tsx", type: "blob", size: 2180),
            RepoTreeEntry(path: "package.json", type: "blob", size: 680),
            RepoTreeEntry(path: "AGENTHUB.md", type: "blob", size: 420)
        ]
        return (resolvedBranch, sampleEntries)
    }

    func fetchFileContent(repositoryID: UUID, branch: String?, path: String) async throws -> String {
        switch path {
        case "package.json":
            return """
            {
              "name": "agenthub-project",
              "private": true,
              "scripts": {
                "dev": "next dev",
                "build": "next build",
                "test": "vitest run"
              }
            }
            """
        case "AGENTHUB.md":
            return "# Project Memory & Instructions\n- Primary AI engine: AntigravitySDKProvider\n- Never auto-merge to main."
        default:
            return "// Simulated preview of \(path) on branch \(branch ?? "main")\nexport default function Component() { return null; }"
        }
    }

    func fetchBranches(repositoryID: UUID) async throws -> [RepoBranchInfo] {
        [
            RepoBranchInfo(name: "main", commitSHA: "a94e943", isProtected: true),
            RepoBranchInfo(name: "agenthub/login-redesign-a1b2", commitSHA: "8f3c102", isProtected: false)
        ]
    }

    func fetchProjectMemory(repositoryID: UUID) async throws -> ProjectMemory? {
        memories[repositoryID] ?? ProjectMemory(
            id: UUID(),
            repositoryID: repositoryID,
            summary: "Next.js + Tailwind UI. Keep auth state isolated and validate all forms before commit.",
            architectureNotes: "Use server actions for mutations; run npm test before publishing preview.",
            preferences: ["AntigravitySDKProvider primary", "Explicit PR approval"],
            updatedAt: Date()
        )
    }

    func saveProjectMemory(repositoryID: UUID, summary: String, architectureNotes: String?) async throws -> ProjectMemory {
        let updated = ProjectMemory(
            id: memories[repositoryID]?.id ?? UUID(),
            repositoryID: repositoryID,
            summary: summary,
            architectureNotes: architectureNotes,
            preferences: memories[repositoryID]?.preferences ?? [],
            updatedAt: Date()
        )
        memories[repositoryID] = updated
        return updated
    }
}

enum MockServiceError: LocalizedError {
    case taskNotFound
    case invalidInput(String)

    var errorDescription: String? {
        switch self {
        case .taskNotFound:
            return "The requested task could not be found."
        case .invalidInput(let message):
            return message
        }
    }
}
