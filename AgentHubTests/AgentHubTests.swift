import XCTest
@testable import AgentHub

@MainActor
final class AgentHubTests: XCTestCase {

    func testTaskStatusLifecycleCompletenessAndTransitions() {
        XCTAssertEqual(TaskStatus.allCases.count, 16)
        XCTAssertTrue(TaskStatus.queued.canTransition(to: .starting))
        XCTAssertTrue(TaskStatus.reviewRequired.canTransition(to: .revisionRequested))
        XCTAssertTrue(TaskStatus.reviewRequired.canTransition(to: .approved))
        XCTAssertTrue(TaskStatus.approved.canTransition(to: .pushing))
        XCTAssertTrue(TaskStatus.pushing.canTransition(to: .prCreated))
        XCTAssertTrue(TaskStatus.prCreated.canTransition(to: .completed))
        XCTAssertFalse(TaskStatus.completed.canTransition(to: .coding))
    }

    func testProviderAbstractionKeepsSDKAndManagedSeparate() {
        let registry = MockCodingProviderRegistry()
        let sdk = registry.profile(for: .antigravitySDK)
        let managed = registry.profile(for: .futureManagedAntigravity)
        let gemini = registry.profile(for: .gemini)

        XCTAssertFalse(sdk.isManagedRemoteAgentsAPI)
        XCTAssertTrue(sdk.isReadyInPhase1Mock)
        XCTAssertTrue(managed.isManagedRemoteAgentsAPI)
        XCTAssertFalse(managed.isReadyInPhase1Mock)
        XCTAssertFalse(CodingProviderKind.futureManagedAntigravity.isSelectableForNewTasks)
        XCTAssertTrue(gemini.isReadyInPhase1Mock)
    }

    func testPreviewURLValidatorRejectsLocalhostAndInsecureURLs() {
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "http://localhost:3000")!))
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "https://localhost:3000")!))
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "https://127.0.0.1:5173")!))
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "https://my-mac.local")!))
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "http://preview.example.com")!))

        XCTAssertTrue(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "https://preview.swaplyone.dev")!))

        let rejectedDeployment = PreviewDeployment(
            url: URL(string: "http://localhost:3000"),
            status: .ready,
            framework: .nextjs,
            buildCommand: "npm run build",
            startCommand: "npm start",
            revisionNumber: 1
        )
        XCTAssertNil(rejectedDeployment.url)
    }

    func testIterativeFeedbackAndApprovalFlowPreservesHistory() async throws {
        let service = MockTaskService(initialTasks: MockDataFactory.sampleTasks)
        let reviewTask = try XCTUnwrap(service.tasks.first(where: { $0.status == .reviewRequired }))
        let originalMessageCount = reviewTask.messages.count
        let originalRevision = reviewTask.revisionCount

        let revised = try await service.requestChanges(
            taskID: reviewTask.id,
            feedback: "Make the primary button rounded-xl and add aria-label."
        )
        XCTAssertEqual(revised.status, .revisionRequested)
        XCTAssertEqual(revised.revisionCount, originalRevision + 1)
        XCTAssertEqual(revised.messages.count, originalMessageCount + 1)

        let approved = try await service.approveVersion(taskID: reviewTask.id)
        XCTAssertEqual(approved.status, .approved)

        let pushed = try await service.approveAndPush(taskID: reviewTask.id)
        XCTAssertEqual(pushed.status, .pushing)
        XCTAssertNotNil(pushed.commitSHA)

        let prTask = try await service.createPullRequest(
            taskID: reviewTask.id,
            title: "Add Google Sign-In",
            body: "Approved from AgentHub iOS"
        )
        XCTAssertEqual(prTask.status, .completed)
        XCTAssertNotNil(prTask.pullRequestNumber)
        XCTAssertNotNil(prTask.pullRequestURL)
    }

    func testNoHardcodedBackendCredentialsInDefaultSettings() {
        let defaults = BackendReadinessSettings.default
        XCTAssertTrue(defaults.supabaseProjectURL.isEmpty)
        XCTAssertTrue(defaults.supabaseAnonKeyPlaceholder.isEmpty)
        XCTAssertFalse(defaults.isSupabaseConfigured)
    }

    func testSupabasePreviewDTOEnforcesCloudHTTPSValidation() {
        let now = Date()
        let unsafeRow = SupabasePreviewRow(
            id: UUID(),
            taskID: UUID(),
            revisionNumber: 1,
            status: "READY",
            previewURL: "http://localhost:3000",
            framework: "Next.js",
            buildCommand: "npm run build",
            startCommand: "npm run start",
            buildLogExcerpt: [],
            buildErrorMessage: nil,
            updatedAt: now,
            expiresAt: now.addingTimeInterval(3600)
        )
        XCTAssertNil(unsafeRow.toDomain(repoName: "SwaplyOne").url)

        let safeRow = SupabasePreviewRow(
            id: UUID(),
            taskID: UUID(),
            revisionNumber: 2,
            status: "READY",
            previewURL: "https://preview.swaplyone.dev",
            framework: "Next.js",
            buildCommand: "npm run build",
            startCommand: "npm run start",
            buildLogExcerpt: ["Built cleanly"],
            buildErrorMessage: nil,
            updatedAt: now,
            expiresAt: now.addingTimeInterval(3600)
        )
        XCTAssertEqual(safeRow.toDomain(repoName: "SwaplyOne").url?.absoluteString, "https://preview.swaplyone.dev")
    }

    func testAppEnvironmentStartsCleanWithZeroDemoDataWithoutSession() async throws {
        let env = AppEnvironment()
        XCTAssertFalse(env.isLiveSupabaseActive)
        let tasks = try await env.taskService.fetchTasks()
        XCTAssertTrue(tasks.isEmpty)
        let repos = try await env.repositoryService.fetchRepositories()
        XCTAssertTrue(repos.isEmpty)
        XCTAssertTrue(env.workspaceStore.profiles.isEmpty)
        XCTAssertTrue(env.aiUsageStore.providerStatuses.isEmpty)
        XCTAssertTrue(env.notificationStore.events.isEmpty)
    }

    func testFailedPreviewRowPreservesBuildErrorWithoutURL() {
        let now = Date()
        let failedRow = SupabasePreviewRow(
            id: UUID(),
            taskID: UUID(),
            revisionNumber: 1,
            status: "FAILED",
            previewURL: nil,
            framework: "Vite",
            buildCommand: "npm run build",
            startCommand: "npm run preview",
            buildLogExcerpt: ["error TS2345: Type mismatch"],
            buildErrorMessage: "Vite build failed",
            updatedAt: now,
            expiresAt: now.addingTimeInterval(3600)
        )
        let domain = failedRow.toDomain(repoName: "analytics-vite")
        XCTAssertEqual(domain.status, .failed)
        XCTAssertNil(domain.url)
        XCTAssertEqual(domain.buildErrorMessage, "Vite build failed")
    }

    func testDeepLinkRouterParsesEcosystemRoutes() {
        let taskID = UUID()
        XCTAssertEqual(AgentHubDeepLink.parse(url: URL(string: "agenthub://task/\(taskID.uuidString)")!), .task(taskID))
        XCTAssertEqual(AgentHubDeepLink.parse(url: URL(string: "agenthub://approval/\(taskID.uuidString)")!), .approval(taskID))
        XCTAssertEqual(AgentHubDeepLink.parse(url: URL(string: "agenthub://ai-usage")!), .aiUsage)
        XCTAssertEqual(AgentHubDeepLink.parse(url: URL(string: "agenthub://ai-usage/budget")!), .budgetSettings)
        XCTAssertEqual(AgentHubDeepLink.parse(url: URL(string: "agenthub://widgets")!), .widgetGallery)
        XCTAssertEqual(AgentHubDeepLink.parse(url: URL(string: "agenthub://notifications/preferences")!), .notificationPreferences)
        XCTAssertNil(AgentHubDeepLink.parse(url: URL(string: "https://example.com")!))
    }

    func testAIUsageNeverFabricatesUnavailableQuotaAndRespectsFallbackAndBudget() {
        let store = AIUsageStore()
        // Antigravity quota telemetry is unavailable -> verifiedPercentage must remain nil
        XCTAssertEqual(store.antigravityUsage.healthState, .unavailable)
        XCTAssertNil(store.antigravityUsage.verifiedPercentage)
        XCTAssertEqual(store.antigravityUsage.remainingQuotaDescription, "Usage unavailable")

        // Fallback disabled -> never silently switches provider
        store.simulateGeminiQuotaExhaustion()
        store.budget.autoFallbackEnabled = false
        let blockedFallback = store.evaluateFallback(from: .gemini)
        XCTAssertEqual(blockedFallback.resolved, .gemini)
        XCTAssertNotNil(blockedFallback.notice)

        // Fallback enabled -> switches cleanly with notice
        store.budget.autoFallbackEnabled = true
        let allowedFallback = store.evaluateFallback(from: .gemini)
        XCTAssertEqual(allowedFallback.resolved, .antigravitySDK)

        // Budget enforcement stops new tasks when limit reached
        store.budget.monthlyLimitUSD = 10.00
        store.budget.estimatedSpendUSD = 10.00
        store.budget.stopNewTasksWhenReached = true
        XCTAssertFalse(store.canStartNewTaskUnderBudget)
    }

    func testWidgetSnapshotFactoryHandlesUnavailableAndEmptyStates() {
        let store = AIUsageStore()
        let unavailableSnap = WidgetSnapshotFactory.buildSnapshot(tasks: [], usageStore: store, state: .unavailableUsage)
        XCTAssertNil(unavailableSnap.geminiUsage.verifiedPercentage)
        XCTAssertEqual(unavailableSnap.geminiUsage.healthState, .unavailable)

        let emptySnap = WidgetSnapshotFactory.buildSnapshot(tasks: [], usageStore: store, state: .empty)
        XCTAssertEqual(emptySnap.taskSummary.activeCount, 0)
        XCTAssertTrue(emptySnap.recentActivity.isEmpty)
        XCTAssertEqual(LiveActivityStage.from(taskStatus: .testing), .runningTests)
        XCTAssertEqual(LiveActivityStage.from(taskStatus: .reviewRequired), .waitingForApproval)
    }

    func testAntigravityIsPrimaryDefaultEngineAcrossSettingsAndRepositories() async throws {
        XCTAssertEqual(BackendReadinessSettings.default.defaultProvider, .antigravitySDK)

        let repositoryService = MockRepositoryService(repositories: MockDataFactory.sampleRepositories)
        let repos = try await repositoryService.fetchRepositories()
        XCTAssertEqual(repos.first?.defaultProvider, .antigravitySDK)

        if let firstRepo = repos.first {
            let updated = try await repositoryService.updateDefaultProvider(
                repositoryID: firstRepo.id,
                provider: .gemini
            )
            XCTAssertEqual(updated.defaultProvider, .gemini)
        }
    }

    func testTaskRecoveryRetryRollbackAndQuestionWorkflow() async throws {
        let repositoryService = MockRepositoryService(repositories: MockDataFactory.sampleRepositories)
        let taskService = MockTaskService(initialTasks: MockDataFactory.sampleTasks)
        let repos = try await repositoryService.fetchRepositories()
        let firstRepo = try XCTUnwrap(repos.first)

        let created = try await taskService.submitNewTask(
            NewTaskSubmission(
                repository: firstRepo,
                providerKind: .antigravitySDK,
                selectedModel: "antigravity-agent-sdk-v1",
                prompt: "Verify recovery & rollback path",
                baseBranch: firstRepo.defaultBranch
            )
        )

        let retried = try await taskService.retryTask(taskID: created.id)
        XCTAssertEqual(retried.retryCount, 1)

        let rolledBack = try await taskService.rollbackTask(taskID: created.id)
        XCTAssertNotNil(rolledBack.rollbackCommitSHA)
        XCTAssertEqual(rolledBack.status, .reviewRequired)

        let questionID = UUID()
        let answered = try await taskService.answerQuestion(
            taskID: created.id,
            questionID: questionID,
            reply: "Default to monthly billing."
        )
        XCTAssertTrue(answered.messages.contains { $0.text == "Default to monthly billing." })
    }

    func testProjectExplorerAndMemoryPersistence() async throws {
        let repositoryService = MockRepositoryService(repositories: MockDataFactory.sampleRepositories)
        let explorerService = MockProjectExplorerService()
        let repos = try await repositoryService.fetchRepositories()
        let firstRepo = try XCTUnwrap(repos.first)

        let tree = try await explorerService.fetchTree(repositoryID: firstRepo.id, branch: nil)
        XCTAssertFalse(tree.entries.isEmpty)

        let fileText = try await explorerService.fetchFileContent(repositoryID: firstRepo.id, branch: "main", path: "AGENTHUB.md")
        XCTAssertTrue(fileText.contains("AntigravitySDKProvider"))

        let branches = try await explorerService.fetchBranches(repositoryID: firstRepo.id)
        XCTAssertTrue(branches.contains { $0.isProtected })

        let saved = try await explorerService.saveProjectMemory(
            repositoryID: firstRepo.id,
            summary: "Use Sakura Design Tokens everywhere",
            architectureNotes: "Always keep main branch protected"
        )
        XCTAssertEqual(saved.summary, "Use Sakura Design Tokens everywhere")
        let loaded = try await explorerService.fetchProjectMemory(repositoryID: firstRepo.id)
        XCTAssertEqual(loaded?.summary, "Use Sakura Design Tokens everywhere")
    }

    func testWorkspaceStoreIsolatesProfilesAndAccountSelections() {
        let now = Date()
        let userID = UUID()
        let store = WorkspaceStore(client: SupabaseHTTPClient(), isLiveProvider: { false })

        let acctAID = UUID()
        let acctBID = UUID()
        let personalProfile = WorkspaceProfile(
            id: UUID(),
            userID: userID,
            name: "Personal",
            profileKind: .personal,
            avatarKey: "golden_retriever",
            accentColorHex: "#E9A6AE",
            defaultAntigravityAccountID: acctAID,
            defaultGitHubConnectionID: nil,
            isArchived: false,
            lastSelectedAt: now,
            createdAt: now,
            updatedAt: now
        )
        let workProfile = WorkspaceProfile(
            id: UUID(),
            userID: userID,
            name: "Work",
            profileKind: .work,
            avatarKey: "sakura_cat",
            accentColorHex: "#A9C5DD",
            defaultAntigravityAccountID: acctBID,
            defaultGitHubConnectionID: nil,
            isArchived: false,
            lastSelectedAt: now,
            createdAt: now,
            updatedAt: now
        )
        store.profiles = [personalProfile, workProfile]

        let acctA = AntigravityAccount(
            id: acctAID,
            userID: userID,
            workspaceProfileID: personalProfile.id,
            label: "Personal AGY",
            authMode: .geminiApiKey,
            accountIdentity: "personal@example.com",
            authStatus: .connected,
            lastValidatedAt: now,
            lastError: nil,
            createdAt: now,
            updatedAt: now
        )
        let acctB = AntigravityAccount(
            id: acctBID,
            userID: userID,
            workspaceProfileID: workProfile.id,
            label: "Work AGY",
            authMode: .vertexExpressKey,
            accountIdentity: "work@example.com",
            authStatus: .connected,
            lastValidatedAt: now,
            lastError: nil,
            createdAt: now,
            updatedAt: now
        )
        store.antigravityAccounts = [acctA, acctB]

        store.activeProfile = personalProfile
        XCTAssertEqual(store.activeProfile?.name, "Personal")
        XCTAssertEqual(store.activeAntigravityAccount?.id, acctA.id)

        store.activeProfile = workProfile
        XCTAssertEqual(store.activeProfile?.name, "Work")
        XCTAssertEqual(store.activeAntigravityAccount?.id, acctB.id)
    }

    func testCreateNewProjectAndStructuredLogDefaults() async throws {
        let repositoryService = MockRepositoryService(repositories: [])
        let profileID = UUID()
        let result = try await repositoryService.createProject(
            CreateNewProjectRequest(
                workspaceProfileID: profileID,
                githubConnectionID: UUID(),
                antigravityAccountID: UUID(),
                name: "sakura-api",
                description: "Python backend",
                organization: nil,
                isPrivate: true,
                technology: "Python / FastAPI",
                initialPrompt: "Build FastAPI health check",
                executionTarget: .githubActions,
                authorizePush: false,
                queueLocalClone: true
            )
        )
        XCTAssertEqual(result.repository.name, "sakura-api")
        XCTAssertEqual(result.task.providerKind, .antigravitySDK)
        XCTAssertFalse(result.task.authorizePush)
        XCTAssertTrue(result.cloneRequestQueued)

        let terminalLog = ExecutionLogEntry(stage: .testing, severity: .step, entryKind: .terminal, message: "$ pytest")
        XCTAssertEqual(terminalLog.entryKind, .terminal)
    }

    func testFiveCoreTabsAndRemoteControlModels() throws {
        XCTAssertEqual(RootTab.allCases, [.home, .projects, .tasks, .approvals, .usage])

        let permJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "task_id": "22222222-2222-2222-2222-222222222222",
          "local_workspace_id": "33333333-3333-3333-3333-333333333333",
          "window_id": "win_edb6a9684cb2",
          "workspace_path": "C:\\\\Users\\\\tallu\\\\Downloads\\\\Kairo\\\\antigravity-ios-app",
          "project_name": "antigravity-ios-app",
          "acp_session_id": "sess-window-a",
          "tool_call_id": "call_1",
          "rpc_request_id": "1",
          "tool_name": "run_command",
          "action_title": "Run npm test",
          "command_line": "npm test",
          "arguments": {"CommandLine": "npm test"},
          "affected_files": ["package.json"],
          "risk_level": "medium",
          "options": [{"optionId": "allow", "name": "Allow", "kind": "allow_once"}],
          "status": "PENDING",
          "created_at": "2026-12-14T12:00:00Z"
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decodedPerm = try decoder.decode(PermissionRequestItem.self, from: permJSON)
        XCTAssertEqual(decodedPerm.toolName, "run_command")
        XCTAssertEqual(decodedPerm.status, .pending)
        XCTAssertEqual(decodedPerm.riskLevel, .medium)
        XCTAssertEqual(decodedPerm.windowID, "win_edb6a9684cb2")
        XCTAssertEqual(decodedPerm.acpSessionID, "sess-window-a")
        XCTAssertEqual(decodedPerm.affectedFiles, ["package.json"])

        let deepURL = URL(string: "sparkflow://approval/11111111-1111-1111-1111-111111111111?task_id=22222222-2222-2222-2222-222222222222&workspace_id=33333333-3333-3333-3333-333333333333&window_id=win_edb6a9684cb2")!
        XCTAssertEqual(
            AgentHubDeepLink.parse(url: deepURL),
            .workspaceRoute(
                workspaceID: UUID(uuidString: "33333333-3333-3333-3333-333333333333"),
                taskID: UUID(uuidString: "22222222-2222-2222-2222-222222222222"),
                permissionID: UUID(uuidString: "11111111-1111-1111-1111-111111111111"),
                windowID: "win_edb6a9684cb2"
            )
        )

        let queued = PromptQueueItem(
            id: UUID(),
            taskID: UUID(),
            promptText: "Improve mobile responsiveness",
            status: .queued,
            position: 1,
            errorMessage: nil,
            createdAt: Date(),
            startedAt: nil,
            completedAt: nil
        )
        XCTAssertEqual(queued.status, .queued)
    }

    func testLocalWorkspaceAndWorkerCapabilitiesDecoding() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let workerJSON = """
        {
          "id": "168c9afd-83b4-4983-958f-b5193cb5cff9",
          "name": "win-lichi",
          "worker_kind": "persistent_vm",
          "status": "online",
          "endpoint_url": "https://example.trycloudflare.com",
          "last_heartbeat_at": "2026-12-15T05:23:08Z",
          "capabilities": {
            "runner": "acp",
            "platform": "win32",
            "node_version": "v26.13.1",
            "agy_cli_version": "1.5.30",
            "uptime_seconds": 3665,
            "tunnel_connected": true,
            "tunnel_provider": "cloudflare_quick_tunnel",
            "ide_running": true,
            "active_window_name": "antigravity-ios-app",
            "active_tasks": 0,
            "agy_usage": {
              "available": true,
              "source": "agy_usage",
              "captured_at": "2026-12-15T05:23:08Z",
              "windows": [
                { "scope": "Gemini Models", "window": "Five Hour Limit Remaining", "remaining": "88%", "resetAt": "2026-12-15T10:23:01Z" }
              ]
            }
          }
        }
        """.data(using: .utf8)!
        let worker = try decoder.decode(CloudWorkerRecord.self, from: workerJSON)
        XCTAssertEqual(worker.name, "win-lichi")
        XCTAssertEqual(worker.capabilities?.runner, "acp")
        XCTAssertEqual(worker.capabilities?.agyCliVersion, "1.5.30")
        XCTAssertEqual(worker.capabilities?.formattedUptime, "1h 1m")
        XCTAssertTrue(worker.isTunnelActive)
        XCTAssertEqual(worker.capabilities?.agyUsage?.windows?.first?.remaining, "88%")

        let wsJSON = """
        {
          "id": "22222222-2222-2222-2222-222222222222",
          "user_id": "33333333-3333-3333-3333-333333333333",
          "workspace_profile_id": "44444444-4444-4444-4444-444444444444",
          "repository_id": null,
          "name": "antigravity-ios-app",
          "project_kind": "hybrid",
          "workspace_path": "C:\\\\Users\\\\tallu\\\\Downloads\\\\Kairo\\\\antigravity-ios-app",
          "current_branch": "main",
          "is_dirty": true,
          "recently_modified_file": "AgentHub/Views/Remote/HomeRemoteView.swift",
          "last_agent_file": "AgentHub/Services/SupabaseServices.swift",
          "last_agent_action": "modified",
          "active_editor_file": "HomeRemoteView.swift",
          "is_live_open": true,
          "is_focused_window": true,
          "live_source": "antigravity_ide",
          "window_id": "win_edb6a9684cb2",
          "process_id": 21492,
          "os_window_handle": "0x103ee",
          "active_session_ids": ["sess-A"],
          "status": "ACTIVE",
          "last_active_at": "2026-12-15T05:23:08Z"
        }
        """.data(using: .utf8)!
        let ws = try decoder.decode(CloudWorkspaceRecord.self, from: wsJSON)
        XCTAssertNil(ws.repositoryID)
        XCTAssertEqual(ws.activeEditorFile, "HomeRemoteView.swift")
        XCTAssertTrue(ws.isEffectivelyLiveOpen)
        XCTAssertEqual(ws.liveStatusLabel, "Focused")
        XCTAssertEqual(ws.shortWindowID, "win_edb6a9684cb2")
        XCTAssertEqual(ws.processID, 21492)
        XCTAssertEqual(ws.sessionIdentifiers, ["sess-A"])
        XCTAssertEqual(ws.displayName, "antigravity-ios-app")
        XCTAssertEqual(ws.lastAgentAction, "modified")
    }
}
