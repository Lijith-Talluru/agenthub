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

    enum CodingKeys: String, CodingKey {
        case id, owner, name, framework
        case defaultBranch = "default_branch"
        case isPrivate = "is_private"
        case instructionsFile = "instructions_file"
        case lastSyncedAt = "last_synced_at"
        case defaultProvider = "default_provider"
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
            defaultProvider: defaultProvider.flatMap(CodingProviderKind.init(rawValue:)) ?? .antigravitySDK
        )
    }
}

struct SupabaseTaskRow: Codable, Sendable {
    let id: UUID
    let displayNumber: Int
    let repositoryID: UUID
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
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, title, status, progress
        case displayNumber = "display_number"
        case repositoryID = "repository_id"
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
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    func toDomain(
        messages: [ConversationMessage] = [],
        logs: [ExecutionLogEntry] = [],
        changedFiles: [CodeChangeFile] = [],
        testSummary: TestRunSummary? = nil,
        preview: PreviewDeployment? = nil
    ) -> AgentTask {
        AgentTask(
            id: id,
            displayNumber: displayNumber,
            title: title,
            repositoryID: repositoryID,
            repositoryName: repositoryName,
            baseBranch: baseBranch,
            featureBranch: featureBranch,
            providerKind: CodingProviderKind(rawValue: providerKind) ?? .gemini,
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
            errorMessage: errorMessage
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
    let message: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, stage, severity, message
        case taskID = "task_id"
        case createdAt = "created_at"
    }

    func toDomain() -> ExecutionLogEntry {
        ExecutionLogEntry(
            id: id,
            timestamp: createdAt,
            stage: TaskStatus(rawValue: stage) ?? .coding,
            severity: LogSeverity(rawValue: severity) ?? .info,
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

    init(client: SupabaseHTTPClient) {
        self.client = client
    }

    func fetchRepositories() async throws -> [RepositoryProject] {
        let rows: [SupabaseRepositoryRow] = try await client.restGet(
            "repositories",
            queryItems: [URLQueryItem(name: "order", value: "last_synced_at.desc")]
        )
        return rows.map { $0.toDomain() }
    }

    func refreshRepositories() async throws -> [RepositoryProject] {
        struct SyncResponse: Decodable {
            let repositories: [SupabaseRepositoryRow]
        }
        let response: SyncResponse = try await client.invokeFunction("github-sync", body: EmptyBody())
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
}

@MainActor
final class SupabaseTaskService: TaskServiceProtocol {
    private let client: SupabaseHTTPClient

    init(client: SupabaseHTTPClient) {
        self.client = client
    }

    func fetchTasks() async throws -> [AgentTask] {
        let rows: [SupabaseTaskRow] = try await client.restGet(
            "tasks",
            queryItems: [URLQueryItem(name: "order", value: "updated_at.desc")]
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

        let messages = (try? await messagesFetch.map { $0.toDomain() }) ?? []
        let logs = (try? await logsFetch.map { $0.toDomain() }) ?? []
        let preview = (try? await previewsFetch.first?.toDomain(repoName: row.repositoryName))
        let changes = (try? await changesFetch.map { $0.toDomain() }) ?? []
        let testSummary = (try? await testsFetch.first?.toDomain())

        return row.toDomain(
            messages: messages,
            logs: logs,
            changedFiles: changes,
            testSummary: testSummary,
            preview: preview
        )
    }

    func submitNewTask(_ submission: NewTaskSubmission) async throws -> AgentTask {
        guard let userID = client.currentSession?.userID else {
            throw SupabaseClientError.unauthenticated
        }

        struct InsertTaskBody: Encodable {
            let user_id: UUID
            let repository_id: UUID
            let repository_name: String
            let title: String
            let base_branch: String
            let feature_branch: String
            let provider_kind: String
            let selected_model: String
            let status: String
            let auto_fallback_enabled: Bool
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
                repository_id: submission.repository.id,
                repository_name: submission.repository.fullName,
                title: title,
                base_branch: submission.baseBranch,
                feature_branch: featureBranch,
                provider_kind: submission.providerKind.rawValue,
                selected_model: submission.selectedModel,
                status: TaskStatus.queued.rawValue,
                auto_fallback_enabled: submission.autoFallbackEnabled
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

private struct EmptyBody: Encodable {}

private struct DispatchRequest: Encodable {
    let task_id: UUID
    let action: String
    let feedback: String?
    let pr_title: String?
    let pr_body: String?
}

private struct DispatchResponse: Decodable {
    let dispatched: Bool?
}
