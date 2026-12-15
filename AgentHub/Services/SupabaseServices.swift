import Foundation

// MARK: - Supabase DTOs

struct SupabaseRepositoryRow: Codable, Sendable {
    let id: UUID
    let owner: String
    let name: String
    let defaultBranch: String
    let framework: String
    let isPrivate: Bool
    let instructionsFile: String?
    let lastSyncedAt: Date
    let defaultProvider: String?
    let workspaceProfileID: UUID?
    let githubConnectionID: UUID?

    enum CodingKeys: String, CodingKey {
        case id, owner, name, framework
        case defaultBranch = "default_branch"
        case isPrivate = "is_private"
        case instructionsFile = "instructions_file"
        case lastSyncedAt = "last_synced_at"
        case defaultProvider = "default_provider"
        case workspaceProfileID = "workspace_profile_id"
        case githubConnectionID = "github_connection_id"
    }

    func toDomain() -> RepositoryProject {
        RepositoryProject(
            id: id,
            owner: owner,
            name: name,
            defaultBranch: defaultBranch,
            framework: WebFrameworkKind(rawValue: framework) ?? .nextjs,
            isPrivate: isPrivate,
            instructionsFile: instructionsFile,
            lastSyncedAt: lastSyncedAt,
            openTaskCount: 0,
            latestPreviewURL: nil,
            defaultProvider: defaultProvider.flatMap(CodingProviderKind.init(rawValue:)) ?? .antigravitySDK,
            workspaceProfileID: workspaceProfileID,
            githubConnectionID: githubConnectionID
        )
    }
}

struct SupabaseTaskRow: Codable, Sendable {
    let id: UUID
    let displayNumber: Int
    let repositoryID: UUID?
    let localWorkspaceID: UUID?
    let localWorkspacePath: String?
    let windowID: String?
    let acpCwd: String?
    let repositoryName: String
    let title: String
    let baseBranch: String
    let featureBranch: String
    let providerKind: String
    let selectedModel: String
    let status: String
    let progress: Double
    let revisionCount: Int
    let commitSHA: String?
    let pullRequestNumber: Int?
    let pullRequestURL: String?
    let errorMessage: String?
    let retryCount: Int?
    let lastCheckpointStage: String?
    let rollbackCommitSHA: String?
    let workspaceProfileID: UUID?
    let antigravityAccountID: UUID?
    let githubConnectionID: UUID?
    let executionTarget: String?
    let planSummary: String?
    let agentExplanation: String?
    let antigravitySessionID: String?
    let authorizePush: Bool?
    let isPaused: Bool?
    let antigravityTier: String?
    let lastUsageSnapshot: AntigravityUsageTelemetry?
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, status, progress
        case displayNumber = "display_number"
        case repositoryID = "repository_id"
        case localWorkspaceID = "local_workspace_id"
        case localWorkspacePath = "local_workspace_path"
        case windowID = "window_id"
        case acpCwd = "acp_cwd"
        case repositoryName = "repository_name"
        case baseBranch = "base_branch"
        case featureBranch = "feature_branch"
        case providerKind = "provider_kind"
        case selectedModel = "selected_model"
        case revisionCount = "revision_count"
        case commitSHA = "commit_sha"
        case pullRequestNumber = "pull_request_number"
        case pullRequestURL = "pull_request_url"
        case errorMessage = "error_message"
        case retryCount = "retry_count"
        case lastCheckpointStage = "last_checkpoint_stage"
        case rollbackCommitSHA = "rollback_commit_sha"
        case workspaceProfileID = "workspace_profile_id"
        case antigravityAccountID = "antigravity_account_id"
        case githubConnectionID = "github_connection_id"
        case executionTarget = "execution_target"
        case planSummary = "plan_summary"
        case agentExplanation = "agent_explanation"
        case antigravitySessionID = "antigravity_session_id"
        case authorizePush = "authorize_push"
        case isPaused = "is_paused"
        case antigravityTier = "antigravity_tier"
        case lastUsageSnapshot = "last_usage_snapshot"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    func toDomain(
        messages: [ConversationMessage] = [],
        logs: [ExecutionLogEntry] = [],
        changedFiles: [CodeChangeFile] = [],
        testSummary: TestRunSummary? = nil,
        preview: PreviewDeployment? = nil,
        pendingQuestions: [AgentQuestion] = []
    ) -> AgentTask {
        AgentTask(
            id: id,
            displayNumber: displayNumber,
            title: title,
            repositoryID: repositoryID ?? localWorkspaceID ?? id,
            repositoryName: repositoryName,
            baseBranch: baseBranch,
            featureBranch: featureBranch,
            providerKind: CodingProviderKind(rawValue: providerKind) ?? .antigravitySDK,
            selectedModel: selectedModel,
            status: TaskStatus(rawValue: status) ?? .queued,
            progress: progress,
            revisionCount: revisionCount,
            createdAt: createdAt,
            updatedAt: updatedAt,
            messages: messages,
            logs: logs,
            changedFiles: changedFiles,
            testSummary: testSummary,
            preview: preview,
            commitSHA: commitSHA,
            pullRequestNumber: pullRequestNumber,
            pullRequestURL: pullRequestURL.flatMap(URL.init(string:)),
            errorMessage: errorMessage,
            retryCount: retryCount ?? 0,
            lastCheckpointStage: lastCheckpointStage,
            rollbackCommitSHA: rollbackCommitSHA,
            pendingQuestions: pendingQuestions,
            workspaceProfileID: workspaceProfileID,
            antigravityAccountID: antigravityAccountID,
            githubConnectionID: githubConnectionID,
            executionTarget: executionTarget.flatMap(WorkerExecutionTarget.init(rawValue:)) ?? .githubActions,
            planSummary: planSummary,
            agentExplanation: agentExplanation,
            antigravitySessionID: antigravitySessionID,
            authorizePush: authorizePush ?? false,
            isPaused: isPaused ?? false,
            antigravityTier: antigravityTier,
            lastUsageSnapshot: lastUsageSnapshot,
            localWorkspaceID: localWorkspaceID,
            localWorkspacePath: localWorkspacePath,
            windowID: windowID,
            acpCwd: acpCwd
        )
    }
}

struct SupabaseAgentQuestionRow: Codable, Sendable {
    let id: UUID
    let taskID: UUID
    let question: String
    let context: String?
    let status: String
    let userReply: String?
    let createdAt: Date
    let answeredAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, question, context, status
        case taskID = "task_id"
        case userReply = "user_reply"
        case createdAt = "created_at"
        case answeredAt = "answered_at"
    }

    func toDomain() -> AgentQuestion {
        AgentQuestion(
            id: id,
            taskID: taskID,
            questionText: question,
            contextSummary: context?.isEmpty == true ? nil : context,
            status: status,
            userReply: userReply,
            createdAt: createdAt,
            answeredAt: answeredAt
        )
    }
}

struct SupabaseProjectMemoryRow: Codable, Sendable {
    let id: UUID
    let repositoryID: UUID
    let summary: String
    let conventions: String?
    let recentDecisions: [String]?
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, summary, conventions
        case repositoryID = "repository_id"
        case recentDecisions = "recent_decisions"
        case updatedAt = "updated_at"
    }

    func toDomain() -> ProjectMemory {
        ProjectMemory(
            id: id,
            repositoryID: repositoryID,
            summary: summary,
            architectureNotes: conventions?.isEmpty == true ? nil : conventions,
            preferences: recentDecisions ?? [],
            updatedAt: updatedAt
        )
    }
}

struct SupabaseMessageRow: Codable, Sendable {
    let id: UUID
    let taskID: UUID
    let sender: String
    let authorLabel: String
    let body: String
    let revisionTag: Int?
    let relatedPreviewURL: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, sender, body
        case taskID = "task_id"
        case authorLabel = "author_label"
        case revisionTag = "revision_tag"
        case relatedPreviewURL = "related_preview_url"
        case createdAt = "created_at"
    }

    func toDomain() -> ConversationMessage {
        ConversationMessage(
            id: id,
            sender: MessageSender(rawValue: sender) ?? .system,
            authorLabel: authorLabel,
            text: body,
            timestamp: createdAt,
            revisionTag: revisionTag,
            relatedPreviewURL: relatedPreviewURL.flatMap { PreviewURLValidator.sanitizedCloudURL(from: $0) }
        )
    }
}

struct SupabaseLogRow: Codable, Sendable {
    let id: UUID
    let taskID: UUID
    let stage: String
    let severity: String
    let entryKind: String?
    let message: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, stage, severity, message
        case taskID = "task_id"
        case entryKind = "entry_kind"
        case createdAt = "created_at"
    }

    func toDomain() -> ExecutionLogEntry {
        ExecutionLogEntry(
            id: id,
            timestamp: createdAt,
            stage: TaskStatus(rawValue: stage) ?? .coding,
            severity: LogSeverity(rawValue: severity) ?? .info,
            entryKind: entryKind.flatMap(LogEntryKind.init(rawValue:)) ?? .log,
            message: message
        )
    }
}

struct SupabasePreviewRow: Codable, Sendable {
    let id: UUID
    let taskID: UUID
    let revisionNumber: Int
    let status: String
    let previewURL: String?
    let framework: String
    let buildCommand: String
    let startCommand: String
    let buildLogExcerpt: [String]
    let buildErrorMessage: String?
    let updatedAt: Date
    let expiresAt: Date

    enum CodingKeys: String, CodingKey {
        case id, status, framework
        case taskID = "task_id"
        case revisionNumber = "revision_number"
        case previewURL = "preview_url"
        case buildCommand = "build_command"
        case startCommand = "start_command"
        case buildLogExcerpt = "build_log_excerpt"
        case buildErrorMessage = "build_error_message"
        case updatedAt = "updated_at"
        case expiresAt = "expires_at"
    }

    func toDomain(repoName: String) -> PreviewDeployment {
        let candidate = previewURL.flatMap { PreviewURLValidator.sanitizedCloudURL(from: $0) }
        return PreviewDeployment(
            id: id,
            url: candidate,
            status: PreviewDeploymentStatus(rawValue: status) ?? .pending,
            framework: WebFrameworkKind(rawValue: framework) ?? .nextjs,
            buildCommand: buildCommand,
            startCommand: startCommand,
            revisionNumber: revisionNumber,
            updatedAt: updatedAt,
            expiresAt: expiresAt,
            buildLogExcerpt: buildLogExcerpt,
            buildErrorMessage: buildErrorMessage,
            mockPageTitle: repoName,
            mockPageHighlights: []
        )
    }
}

struct SupabaseCodeChangeRow: Codable, Sendable {
    let id: UUID
    let filePath: String
    let changeKind: String
    let additions: Int
    let deletions: Int
    let summary: String
    let diffLines: [SupabaseDiffLineDTO]

    enum CodingKeys: String, CodingKey {
        case id, additions, deletions, summary
        case filePath = "file_path"
        case changeKind = "change_kind"
        case diffLines = "diff_lines"
    }

    func toDomain() -> CodeChangeFile {
        CodeChangeFile(
            id: id,
            path: filePath,
            kind: FileChangeKind(rawValue: changeKind) ?? .modified,
            additions: additions,
            deletions: deletions,
            summary: summary,
            diffLines: diffLines.map { $0.toDomain() }
        )
    }
}

struct SupabaseDiffLineDTO: Codable, Sendable {
    let oldLineNumber: Int?
    let newLineNumber: Int?
    let kind: String
    let content: String

    enum CodingKeys: String, CodingKey {
        case kind, content
        case oldLineNumber = "old_line_number"
        case newLineNumber = "new_line_number"
    }

    func toDomain() -> DiffLine {
        DiffLine(
            oldLineNumber: oldLineNumber,
            newLineNumber: newLineNumber,
            kind: DiffLineKind(rawValue: kind) ?? .context,
            content: content
        )
    }
}

struct SupabaseTestRunRow: Codable, Sendable {
    let totalCount: Int
    let passedCount: Int
    let failedCount: Int
    let lintPassed: Bool
    let buildPassed: Bool
    let command: String
    let durationSeconds: Double
    let executedAt: Date
    let cases: [SupabaseTestCaseDTO]

    enum CodingKeys: String, CodingKey {
        case command, cases
        case totalCount = "total_count"
        case passedCount = "passed_count"
        case failedCount = "failed_count"
        case lintPassed = "lint_passed"
        case buildPassed = "build_passed"
        case durationSeconds = "duration_seconds"
        case executedAt = "executed_at"
    }

    func toDomain() -> TestRunSummary {
        TestRunSummary(
            totalCount: totalCount,
            passedCount: passedCount,
            failedCount: failedCount,
            lintPassed: lintPassed,
            buildPassed: buildPassed,
            command: command,
            durationSeconds: durationSeconds,
            executedAt: executedAt,
            cases: cases.map { $0.toDomain() }
        )
    }
}

struct SupabaseTestCaseDTO: Codable, Sendable {
    let suiteName: String
    let testName: String
    let passed: Bool
    let durationMs: Int
    let failureMessage: String?

    enum CodingKeys: String, CodingKey {
        case passed
        case suiteName = "suite_name"
        case testName = "test_name"
        case durationMs = "duration_ms"
        case failureMessage = "failure_message"
    }

    func toDomain() -> TestCaseResult {
        TestCaseResult(
            suiteName: suiteName,
            testName: testName,
            passed: passed,
            durationMs: durationMs,
            failureMessage: failureMessage
        )
    }
}

// MARK: - Live Phase 2 Services

@MainActor
final class SupabaseRepositoryService: RepositoryServiceProtocol {
    private let client: SupabaseHTTPClient
    private let activeProfileID: () -> UUID?

    init(client: SupabaseHTTPClient, activeProfileID: @escaping () -> UUID? = { nil }) {
        self.client = client
        self.activeProfileID = activeProfileID
    }

    func fetchRepositories() async throws -> [RepositoryProject] {
        guard let profileID = activeProfileID() else { return [] }
        let rows: [SupabaseRepositoryRow] = try await client.restGet(
            "repositories",
            queryItems: [
                URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"),
                URLQueryItem(name: "order", value: "last_synced_at.desc")
            ]
        )
        return rows.map { $0.toDomain() }
    }

    func refreshRepositories() async throws -> [RepositoryProject] {
        guard let profileID = activeProfileID() else {
            throw SupabaseClientError.serverError(statusCode: 400, message: "Select a workspace profile before syncing repositories.")
        }
        struct SyncBody: Encodable {
            let workspace_profile_id: UUID
        }
        struct SyncResponse: Decodable {
            let repositories: [SupabaseRepositoryRow]
        }
        let response: SyncResponse = try await client.invokeFunction(
            "github-sync",
            body: SyncBody(workspace_profile_id: profileID)
        )
        return response.repositories.map { $0.toDomain() }
    }

    func updateDefaultProvider(repositoryID: UUID, provider: CodingProviderKind) async throws -> RepositoryProject {
        struct PatchRepoBody: Encodable {
            let default_provider: String
        }
        let rows: [SupabaseRepositoryRow] = try await client.restPatch(
            "repositories",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(repositoryID.uuidString)")],
            body: PatchRepoBody(default_provider: provider.rawValue)
        )
        guard let updated = rows.first else { throw SupabaseClientError.invalidResponse }
        return updated.toDomain()
    }

    func createProject(_ request: CreateNewProjectRequest) async throws -> CreateNewProjectResult {
        struct Body: Encodable {
            let workspace_profile_id: UUID
            let github_connection_id: UUID?
            let antigravity_account_id: UUID?
            let name: String
            let description: String
            let organization: String?
            let is_private: Bool
            let technology: String
            let initial_prompt: String
            let execution_target: String
            let authorize_push: Bool
            let queue_local_clone: Bool
        }
        struct Response: Decodable {
            let repository: SupabaseRepositoryRow
            let task: SupabaseTaskRow
            let dispatched: Bool?
            let local_clone_request: LocalCloneRequest?
        }
        let res: Response = try await client.invokeFunction(
            "create-project",
            body: Body(
                workspace_profile_id: request.workspaceProfileID,
                github_connection_id: request.githubConnectionID,
                antigravity_account_id: request.antigravityAccountID,
                name: request.name,
                description: request.description,
                organization: request.organization?.isEmpty == true ? nil : request.organization,
                is_private: request.isPrivate,
                technology: request.technology,
                initial_prompt: request.initialPrompt,
                execution_target: request.executionTarget.rawValue,
                authorize_push: request.authorizePush,
                queue_local_clone: request.queueLocalClone
            )
        )
        return CreateNewProjectResult(
            repository: res.repository.toDomain(),
            task: res.task.toDomain(),
            dispatched: res.dispatched ?? false,
            cloneRequestQueued: res.local_clone_request != nil
        )
    }
}

@MainActor
final class SupabaseTaskService: TaskServiceProtocol {
    private let client: SupabaseHTTPClient
    private let activeProfileID: () -> UUID?

    init(client: SupabaseHTTPClient, activeProfileID: @escaping () -> UUID? = { nil }) {
        self.client = client
        self.activeProfileID = activeProfileID
    }

    func fetchTasks() async throws -> [AgentTask] {
        guard let profileID = activeProfileID() else { return [] }
        let rows: [SupabaseTaskRow] = try await client.restGet(
            "tasks",
            queryItems: [
                URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"),
                URLQueryItem(name: "order", value: "updated_at.desc")
            ]
        )
        return rows.map { $0.toDomain() }
    }

    func fetchTask(id: UUID) async throws -> AgentTask? {
        let rows: [SupabaseTaskRow] = try await client.restGet(
            "tasks",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(id.uuidString)")]
        )
        guard let row = rows.first else { return nil }

        async let messagesFetch: [SupabaseMessageRow] = client.restGet(
            "task_messages",
            queryItems: [
                URLQueryItem(name: "task_id", value: "eq.\(id.uuidString)"),
                URLQueryItem(name: "order", value: "created_at.asc")
            ]
        )
        async let logsFetch: [SupabaseLogRow] = client.restGet(
            "task_logs",
            queryItems: [
                URLQueryItem(name: "task_id", value: "eq.\(id.uuidString)"),
                URLQueryItem(name: "order", value: "created_at.asc")
            ]
        )
        async let previewsFetch: [SupabasePreviewRow] = client.restGet(
            "task_previews",
            queryItems: [
                URLQueryItem(name: "task_id", value: "eq.\(id.uuidString)"),
                URLQueryItem(name: "order", value: "revision_number.desc"),
                URLQueryItem(name: "limit", value: "1")
            ]
        )
        async let changesFetch: [SupabaseCodeChangeRow] = client.restGet(
            "task_code_changes",
            queryItems: [
                URLQueryItem(name: "task_id", value: "eq.\(id.uuidString)"),
                URLQueryItem(name: "revision_number", value: "eq.\(row.revisionCount)")
            ]
        )
        async let testsFetch: [SupabaseTestRunRow] = client.restGet(
            "task_test_runs",
            queryItems: [
                URLQueryItem(name: "task_id", value: "eq.\(id.uuidString)"),
                URLQueryItem(name: "revision_number", value: "eq.\(row.revisionCount)"),
                URLQueryItem(name: "order", value: "executed_at.desc"),
                URLQueryItem(name: "limit", value: "1")
            ]
        )
        async let questionsFetch: [SupabaseAgentQuestionRow] = client.restGet(
            "agent_questions",
            queryItems: [
                URLQueryItem(name: "task_id", value: "eq.\(id.uuidString)"),
                URLQueryItem(name: "order", value: "created_at.desc")
            ]
        )

        let messages = (try? await messagesFetch.map { $0.toDomain() }) ?? []
        let logs = (try? await logsFetch.map { $0.toDomain() }) ?? []
        let preview = (try? await previewsFetch.first?.toDomain(repoName: row.repositoryName))
        let changes = (try? await changesFetch.map { $0.toDomain() }) ?? []
        let testSummary = (try? await testsFetch.first?.toDomain())
        let questions = (try? await questionsFetch.map { $0.toDomain() }) ?? []

        return row.toDomain(
            messages: messages,
            logs: logs,
            changedFiles: changes,
            testSummary: testSummary,
            preview: preview,
            pendingQuestions: questions
        )
    }

    func submitNewTask(_ submission: NewTaskSubmission) async throws -> AgentTask {
        guard let userID = client.currentSession?.userID else {
            throw SupabaseClientError.unauthenticated
        }
        guard let profileID = submission.workspaceProfileID ?? activeProfileID() else {
            throw SupabaseClientError.serverError(statusCode: 400, message: "Select a workspace profile first.")
        }

        struct InsertTaskBody: Encodable {
            let user_id: UUID
            let workspace_profile_id: UUID
            let antigravity_account_id: UUID?
            let github_connection_id: UUID?
            let repository_id: UUID?
            let local_workspace_id: UUID?
            let local_workspace_path: String?
            let window_id: String?
            let repository_name: String
            let title: String
            let base_branch: String
            let feature_branch: String
            let provider_kind: String
            let selected_model: String
            let execution_target: String
            let status: String
            let auto_fallback_enabled: Bool
            let idempotency_key: String
        }

        struct InsertMessageBody: Encodable {
            let task_id: UUID
            let user_id: UUID
            let sender: String
            let author_label: String
            let body: String
            let revision_tag: Int
        }

        let shortID = String(UUID().uuidString.prefix(4)).lowercased()
        let featureBranch = "agenthub/task-\(shortID)"
        let title = String(submission.prompt.trimmingCharacters(in: .whitespacesAndNewlines).prefix(64))

        let inserted: [SupabaseTaskRow] = try await client.restPost(
            "tasks",
            body: InsertTaskBody(
                user_id: userID,
                workspace_profile_id: profileID,
                antigravity_account_id: submission.antigravityAccountID,
                github_connection_id: submission.githubConnectionID ?? submission.repository?.githubConnectionID,
                repository_id: submission.repository?.id,
                local_workspace_id: submission.localWorkspace?.id,
                local_workspace_path: submission.localWorkspace?.workspacePath,
                window_id: submission.localWorkspace?.shortWindowID,
                repository_name: submission.targetDisplayName,
                title: title,
                base_branch: submission.baseBranch,
                feature_branch: featureBranch,
                provider_kind: submission.providerKind.rawValue,
                selected_model: submission.selectedModel,
                execution_target: submission.executionTarget.rawValue,
                status: TaskStatus.queued.rawValue,
                auto_fallback_enabled: submission.autoFallbackEnabled,
                idempotency_key: UUID().uuidString
            )
        )
        guard let created = inserted.first else {
            throw SupabaseClientError.invalidResponse
        }

        let msgRows: [SupabaseMessageRow] = try await client.restPost(
            "task_messages",
            body: InsertMessageBody(
                task_id: created.id,
                user_id: userID,
                sender: "user",
                author_label: "You",
                body: submission.prompt,
                revision_tag: 1
            )
        )

        let _: DispatchResponse = try await client.invokeFunction(
            "dispatch-task",
            body: DispatchRequest(task_id: created.id, action: "start", feedback: nil, pr_title: nil, pr_body: nil)
        )

        return created.toDomain(messages: msgRows.map { $0.toDomain() })
    }

    func requestChanges(taskID: UUID, feedback: String) async throws -> AgentTask {
        let _: DispatchResponse = try await client.invokeFunction(
            "dispatch-task",
            body: DispatchRequest(task_id: taskID, action: "revise", feedback: feedback, pr_title: nil, pr_body: nil)
        )
        guard let refreshed = try await fetchTask(id: taskID) else {
            throw SupabaseClientError.invalidResponse
        }
        return refreshed
    }

    func approveVersion(taskID: UUID) async throws -> AgentTask {
        struct PatchBody: Encodable {
            let status: String
            let progress: Double
        }
        let rows: [SupabaseTaskRow] = try await client.restPatch(
            "tasks",
            queryItems: [URLQueryItem(name: "id", value: "eq.\(taskID.uuidString)")],
            body: PatchBody(status: TaskStatus.approved.rawValue, progress: 0.85)
        )
        guard let updated = rows.first else { throw SupabaseClientError.invalidResponse }
        return updated.toDomain()
    }

    func approveAndPush(taskID: UUID) async throws -> AgentTask {
        let _: DispatchResponse = try await client.invokeFunction(
            "dispatch-task",
            body: DispatchRequest(task_id: taskID, action: "push", feedback: nil, pr_title: nil, pr_body: nil)
        )
        guard let refreshed = try await fetchTask(id: taskID) else {
            throw SupabaseClientError.invalidResponse
        }
        return refreshed
    }

    func createPullRequest(taskID: UUID, title: String, body: String) async throws -> AgentTask {
        let _: DispatchResponse = try await client.invokeFunction(
            "dispatch-task",
            body: DispatchRequest(task_id: taskID, action: "create_pr", feedback: nil, pr_title: title, pr_body: body)
        )
        guard let refreshed = try await fetchTask(id: taskID) else {
            throw SupabaseClientError.invalidResponse
        }
        return refreshed
    }

    func cancelTask(taskID: UUID) async throws -> AgentTask {
        let _: DispatchResponse = try await client.invokeFunction(
            "dispatch-task",
            body: DispatchRequest(task_id: taskID, action: "cancel", feedback: nil, pr_title: nil, pr_body: nil)
        )
        guard let refreshed = try await fetchTask(id: taskID) else {
            throw SupabaseClientError.invalidResponse
        }
        return refreshed
    }

    func retryTask(taskID: UUID) async throws -> AgentTask {
        let _: DispatchResponse = try await client.invokeFunction(
            "dispatch-task",
            body: DispatchRequest(task_id: taskID, action: "retry", feedback: nil, pr_title: nil, pr_body: nil)
        )
        guard let refreshed = try await fetchTask(id: taskID) else {
            throw SupabaseClientError.invalidResponse
        }
        return refreshed
    }

    func rollbackTask(taskID: UUID) async throws -> AgentTask {
        let _: DispatchResponse = try await client.invokeFunction(
            "dispatch-task",
            body: DispatchRequest(task_id: taskID, action: "rollback", feedback: nil, pr_title: nil, pr_body: nil)
        )
        guard let refreshed = try await fetchTask(id: taskID) else {
            throw SupabaseClientError.invalidResponse
        }
        return refreshed
    }

    func answerQuestion(taskID: UUID, questionID: UUID?, reply: String) async throws -> AgentTask {
        let _: DispatchResponse = try await client.invokeFunction(
            "dispatch-task",
            body: DispatchRequest(
                task_id: taskID,
                action: "answer_question",
                feedback: reply,
                question_id: questionID,
                pr_title: nil,
                pr_body: nil
            )
        )
        guard let refreshed = try await fetchTask(id: taskID) else {
            throw SupabaseClientError.invalidResponse
        }
        return refreshed
    }

    func resetMockData() async {
        // No-op on live Supabase backend.
    }
}

@MainActor
final class SupabasePreviewService: PreviewServiceProtocol {
    private let client: SupabaseHTTPClient

    init(client: SupabaseHTTPClient) {
        self.client = client
    }

    func validatePreviewURL(_ url: URL?) -> Bool {
        guard let url else { return false }
        return PreviewURLValidator.isValidCloudPreviewURL(url)
    }

    func fetchPreviewDeployment(for taskID: UUID) async throws -> PreviewDeployment? {
        let rows: [SupabasePreviewRow] = try await client.restGet(
            "task_previews",
            queryItems: [
                URLQueryItem(name: "task_id", value: "eq.\(taskID.uuidString)"),
                URLQueryItem(name: "order", value: "revision_number.desc"),
                URLQueryItem(name: "limit", value: "1")
            ]
        )
        return rows.first?.toDomain(repoName: "Preview")
    }
}

@MainActor
final class SupabaseProjectExplorerService: ProjectExplorerServiceProtocol {
    private let client: SupabaseHTTPClient
    private let activeProfileID: () -> UUID?

    init(client: SupabaseHTTPClient, activeProfileID: @escaping () -> UUID? = { nil }) {
        self.client = client
        self.activeProfileID = activeProfileID
    }

    func fetchTree(repositoryID: UUID, branch: String?) async throws -> (branch: String, entries: [RepoTreeEntry]) {
        struct Body: Encodable {
            let repository_id: UUID
            let action: String
            let branch: String?
        }
        struct Response: Decodable {
            let branch: String
            let entries: [RepoTreeEntry]
        }
        let resp: Response = try await client.invokeFunction(
            "github-files",
            body: Body(repository_id: repositoryID, action: "tree", branch: branch)
        )
        return (resp.branch, resp.entries)
    }

    func fetchFileContent(repositoryID: UUID, branch: String?, path: String) async throws -> String {
        struct Body: Encodable {
            let repository_id: UUID
            let action: String
            let branch: String?
            let path: String
        }
        struct Response: Decodable {
            let content: String
        }
        let resp: Response = try await client.invokeFunction(
            "github-files",
            body: Body(repository_id: repositoryID, action: "file", branch: branch, path: path)
        )
        return resp.content
    }

    func fetchBranches(repositoryID: UUID) async throws -> [RepoBranchInfo] {
        struct Body: Encodable {
            let repository_id: UUID
            let action: String
        }
        struct BranchDTO: Decodable {
            let name: String
            let sha: String
            let protected: Bool
        }
        struct Response: Decodable {
            let branches: [BranchDTO]
        }
        let resp: Response = try await client.invokeFunction(
            "github-files",
            body: Body(repository_id: repositoryID, action: "branches")
        )
        return resp.branches.map {
            RepoBranchInfo(name: $0.name, commitSHA: $0.sha, isProtected: $0.protected)
        }
    }

    func fetchProjectMemory(repositoryID: UUID) async throws -> ProjectMemory? {
        var items = [
            URLQueryItem(name: "repository_id", value: "eq.\(repositoryID.uuidString)"),
            URLQueryItem(name: "limit", value: "1")
        ]
        if let profileID = activeProfileID() {
            items.append(URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"))
        }
        let rows: [SupabaseProjectMemoryRow] = try await client.restGet("project_memories", queryItems: items)
        return rows.first?.toDomain()
    }

    func saveProjectMemory(repositoryID: UUID, summary: String, architectureNotes: String?) async throws -> ProjectMemory {
        guard let userID = client.currentSession?.userID else {
            throw SupabaseClientError.unauthenticated
        }
        let profileID = activeProfileID()
        struct UpsertBody: Encodable {
            let user_id: UUID
            let workspace_profile_id: UUID?
            let repository_id: UUID
            let summary: String
            let conventions: String
        }
        let conflict = profileID != nil ? "workspace_profile_id,repository_id" : "user_id,repository_id"
        let rows: [SupabaseProjectMemoryRow] = try await client.restUpsert(
            "project_memories",
            onConflict: conflict,
            body: UpsertBody(
                user_id: userID,
                workspace_profile_id: profileID,
                repository_id: repositoryID,
                summary: summary,
                conventions: architectureNotes ?? ""
            )
        )
        guard let saved = rows.first else {
            throw SupabaseClientError.invalidResponse
        }
        return saved.toDomain()
    }
}

private struct EmptyBody: Encodable {}

private struct DispatchRequest: Encodable {
    let task_id: UUID
    let action: String
    let feedback: String?
    let question_id: UUID?
    let pr_title: String?
    let pr_body: String?

    init(
        task_id: UUID,
        action: String,
        feedback: String?,
        question_id: UUID? = nil,
        pr_title: String?,
        pr_body: String?
    ) {
        self.task_id = task_id
        self.action = action
        self.feedback = feedback
        self.question_id = question_id
        self.pr_title = pr_title
        self.pr_body = pr_body
    }
}

private struct DispatchResponse: Decodable {
    let dispatched: Bool?
}
