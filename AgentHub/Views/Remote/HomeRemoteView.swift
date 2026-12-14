import SwiftUI

struct HomeRemoteView: View {
    @Bindable var environment: AppEnvironment

    @State private var selectedRepoID: UUID?
    @State private var selectedTaskID: UUID?
    @State private var promptDraft: String = ""
    @State private var speechService = SpeechPromptService()
    @State private var isSubmitting = false
    @State private var isRefreshing = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?
    @State private var isShowingCreateProject = false
    @State private var previewTaskID: UUID?
    @State private var diffTask: AgentTask?
    @State private var detailTaskID: UUID?
    @State private var isConfirmingPush = false

    private var selectedRepo: RepositoryProject? {
        if let selectedRepoID, let found = environment.repositories.first(where: { $0.id == selectedRepoID }) {
            return found
        }
        return environment.repositories.first
    }

    private var activeTask: AgentTask? {
        if let id = selectedTaskID ?? environment.selectedTaskIDForNavigation,
           let match = environment.taskService.tasks.first(where: { $0.id == id }) {
            return match
        }
        if let repo = selectedRepo,
           let repoTask = environment.taskService.tasks.first(where: { $0.repositoryID == repo.id }) {
            return repoTask
        }
        return environment.taskService.tasks.first
    }

    private var onlineWorkers: [CloudWorkerRecord] {
        environment.workspaceStore.onlineWorkers
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.canvasBackground.ignoresSafeArea()
            SakuraTopWatermark(height: 190, opacity: 0.45)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerBanner
                    cloudStatusBanner

                    if environment.remoteControlStore.pendingPermissionsCount > 0 {
                        pendingPermissionsAlert
                    }

                    if let feedbackMessage {
                        infoBanner(feedbackMessage, isError: false)
                    }
                    if let errorMessage {
                        infoBanner(errorMessage, isError: true)
                    }

                    projectSection
                    promptComposerCard
                    activeSessionSection

                    if let task = activeTask {
                        livePreviewSection(task)
                        liveActivitySection(task)
                    }

                    compactUsageSummaryCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .refreshable {
                await reloadAll()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $isShowingCreateProject) {
            NavigationStack {
                CreateNewProjectView(environment: environment) { created in
                    selectedRepoID = created.repository.id
                    selectedTaskID = created.task.id
                    Task { await reloadAll() }
                }
            }
        }
        .sheet(item: Binding(
            get: { previewTaskID.map { IdentifiableUUID(id: $0) } },
            set: { previewTaskID = $0?.id }
        )) { wrapped in
            NavigationStack {
                PreviewBrowserView(environment: environment, taskID: wrapped.id)
            }
        }
        .sheet(item: $diffTask) { task in
            NavigationStack {
                CodeDiffView(task: task)
            }
        }
        .sheet(item: Binding(
            get: { detailTaskID.map { IdentifiableUUID(id: $0) } },
            set: { detailTaskID = $0?.id }
        )) { wrapped in
            NavigationStack {
                TaskDetailView(environment: environment, taskID: wrapped.id)
            }
        }
        .confirmationDialog("Commit and push changes to feature branch?", isPresented: $isConfirmingPush, titleVisibility: .visible) {
            Button("Push to Feature Branch") {
                if let task = activeTask {
                    Task { await performApproveAndPush(task) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Changes push strictly to the task feature branch. Merging into main still requires your explicit GitHub approval.")
        }
        .task {
            await reloadAll()
        }
    }

    private var headerBanner: some View {
        HStack(spacing: 12) {
            Image("AppMascotLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(AppTheme.subtleGold.opacity(0.65), lineWidth: 1.5)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("SparkFlow")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text("Remote Google Antigravity Command Center")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Spacer()

            Button {
                Task { await reloadAll() }
            } label: {
                Image(systemName: isRefreshing ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(9)
                    .background(AppTheme.softWhite, in: Circle())
                    .overlay(Circle().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
            }
        }
    }

    private var cloudStatusBanner: some View {
        let isOnline = !onlineWorkers.isEmpty
        return SectionCard {
            HStack(spacing: 10) {
                Circle()
                    .fill(isOnline ? AppTheme.success : AppTheme.warning)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isOnline ? "Persistent Cloud Worker Online" : "No Persistent Cloud Worker Online")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(isOnline
                         ? "\(onlineWorkers.first?.name ?? "Cloud VM") ready — works while your laptop is OFF."
                         : "Start your persistent cloud VM (`worker-server.mjs`) authenticated with `agy login --no-browser`.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
            }
        }
    }

    private var pendingPermissionsAlert: some View {
        Button {
            environment.selectedTab = .permissions
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "hand.raised.fill")
                    .font(.title3)
                    .foregroundStyle(AppTheme.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(environment.remoteControlStore.pendingPermissionsCount) Permission Request(s) Waiting")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Antigravity is paused until you ACCEPT or REJECT.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.warning)
            }
            .padding(14)
            .background(AppTheme.warningSoft, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                    .strokeBorder(AppTheme.warning.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var projectSection: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Current Project")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Button {
                        isShowingCreateProject = true
                    } label: {
                        Label("New Project", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.inkButton)
                }

                if environment.repositories.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Connect a GitHub account or create a project to begin.")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                        HStack(spacing: 10) {
                            Button("Sync GitHub") {
                                Task { await syncRepositories() }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                            Button("Connect GitHub in Usage") {
                                environment.selectedTab = .usage
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.plain)
                            .foregroundStyle(AppTheme.mutedVermilion)
                        }
                    }
                } else {
                    HStack {
                        Menu {
                            ForEach(environment.repositories) { repo in
                                Button(repo.fullName) {
                                    selectedRepoID = repo.id
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "folder.fill")
                                    .foregroundStyle(AppTheme.mutedVermilion)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(selectedRepo?.fullName ?? "")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Text("\(selectedRepo?.framework.rawValue ?? "Project") · branch \(selectedRepo?.defaultBranch ?? "main")")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                            .padding(10)
                            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task { await syncRepositories() }
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.subheadline)
                                .padding(10)
                                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var promptComposerCard: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Send Prompt to Antigravity")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Button {
                        Task {
                            await speechService.toggleRecording { transcript in
                                promptDraft = transcript
                            }
                        }
                    } label: {
                        Label(speechService.isRecording ? "Stop" : "Voice", systemImage: speechService.isRecording ? "stop.circle.fill" : "mic.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(speechService.isRecording ? AppTheme.danger : AppTheme.mutedVermilion)
                    }
                    .buttonStyle(.plain)
                }

                TextField("Describe what Antigravity should build, fix, or inspect in the cloud...", text: $promptDraft, axis: .vertical)
                    .lineLimit(3...6)
                    .padding(12)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if let speechErr = speechService.errorMessage {
                    Text(speechErr)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.danger)
                }

                InkPillButton(
                    title: isSubmitting ? "Sending to Cloud..." : "Run in Antigravity Cloud",
                    trailingSymbol: "paperplane.fill"
                ) {
                    Task { await submitPromptFromHome() }
                }
                .disabled(isSubmitting || selectedRepo == nil || promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var activeSessionSection: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Active Antigravity Session")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    if let task = activeTask {
                        StatusBadge(status: task.status, compact: true)
                    }
                }

                if let task = activeTask {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("#\(task.displayNumber) · \(task.title)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("Branch: \(task.featureBranch) · Repo: \(task.repositoryName)")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        if let tier = task.antigravityTier {
                            Text("Runtime: \(tier)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.mutedVermilion)
                        }
                        if let explanation = task.agentExplanation, !explanation.isEmpty {
                            Text(explanation)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(4)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        if let err = task.errorMessage, !err.isEmpty {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(AppTheme.danger)
                        }
                    }

                    HStack(spacing: 8) {
                        if task.status.isActiveExecution {
                            Button("Pause") {
                                Task {
                                    try? await environment.remoteControlStore.pauseTask(taskID: task.id)
                                    await reloadAll()
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        } else if task.status == .paused || task.isPaused {
                            Button("Resume") {
                                Task {
                                    try? await environment.remoteControlStore.resumeTask(taskID: task.id)
                                    await reloadAll()
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.inkButton)
                        }

                        if !task.changedFiles.isEmpty {
                            Button("Diffs (\(task.changedFiles.count))") {
                                diffTask = task
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        }

                        Button("Full Details") {
                            detailTaskID = task.id
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)

                        if task.status == .reviewRequired {
                            Button("Approve & Push") {
                                isConfirmingPush = true
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.success)
                        }
                    }
                } else {
                    Text("No active tasks yet. Send your first coding prompt above.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
    }

    private func livePreviewSection(_ task: AgentTask) -> some View {
        let isNativeIOS = selectedRepo?.framework == .swift || task.preview?.framework == .swift
        return SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(isNativeIOS ? "iOS Build & Tests" : "Live Cloud Preview")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    if let testSummary = task.testSummary {
                        Text("\(testSummary.passedCount)/\(testSummary.totalCount) tests")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(testSummary.failedCount == 0 ? AppTheme.success : AppTheme.danger)
                    }
                }

                if isNativeIOS {
                    Text("Native Swift/iOS projects display real build & test telemetry here instead of a web preview URL.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    if let err = task.preview?.buildErrorMessage {
                        Text(err)
                            .font(.caption.monospaced())
                            .foregroundStyle(AppTheme.danger)
                    }
                } else if let preview = task.preview, let url = preview.url {
                    Text(url.absoluteString)
                        .font(.caption.monospaced())
                        .foregroundStyle(AppTheme.accent)
                        .lineLimit(1)
                    Button {
                        previewTaskID = task.id
                    } label: {
                        Label("Open Live Preview", systemImage: "safari.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.inkButton)
                } else if let buildErr = task.preview?.buildErrorMessage {
                    Text("Preview build error: \(buildErr)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.danger)
                } else {
                    Text("Preview URL will appear here automatically once the cloud worker builds and deploys your branch.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
    }

    private func liveActivitySection(_ task: AgentTask) -> some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Live Activity")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Button("Prompts Queue") {
                        environment.selectedTab = .prompts
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)
                }

                if task.logs.isEmpty {
                    Text("Waiting for worker activity events...")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    ForEach(task.logs.suffix(6).reversed()) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Text(entry.entryKind.displayLabel.uppercased())
                                .font(.caption2.monospaced().weight(.bold))
                                .foregroundStyle(AppTheme.mutedVermilion)
                                .frame(width: 58, alignment: .leading)
                            Text(entry.message)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(2)
                        }
                    }
                }
            }
        }
    }

    private var compactUsageSummaryCard: some View {
        Button {
            environment.selectedTab = .usage
        } label: {
            SectionCard {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Google AI Pro & Usage")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        if let acct = environment.workspaceStore.activeAntigravityAccount {
                            Text("\(acct.label) · \(acct.accountIdentity)")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        } else {
                            Text(environment.aiUsageStore.antigravityUsage.rateLimitStatus)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textMuted)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func infoBanner(_ text: String, isError: Bool) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(isError ? AppTheme.danger : AppTheme.success)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isError ? AppTheme.dangerSoft : AppTheme.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func reloadAll() async {
        isRefreshing = true
        defer { isRefreshing = false }
        await environment.reloadActiveWorkspaceData()
        if let activeID = activeTask?.id {
            _ = try? await environment.taskService.fetchTask(id: activeID)
        }
    }

    private func syncRepositories() async {
        errorMessage = nil
        do {
            let synced = try await environment.repositoryService.refreshRepositories()
            environment.repositories = synced
            feedbackMessage = "Synced \(synced.count) repository(s) from GitHub."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submitPromptFromHome() async {
        guard let repo = selectedRepo else { return }
        let trimmed = promptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        speechService.stopRecording()

        isSubmitting = true
        errorMessage = nil
        feedbackMessage = nil
        defer { isSubmitting = false }

        do {
            let created = try await environment.taskService.submitNewTask(
                NewTaskSubmission(
                    repository: repo,
                    providerKind: .antigravitySDK,
                    selectedModel: "agy-pro-default",
                    prompt: trimmed,
                    baseBranch: repo.defaultBranch,
                    autoFallbackEnabled: false,
                    workspaceProfileID: environment.workspaceStore.activeProfile?.id,
                    antigravityAccountID: environment.workspaceStore.activeAntigravityAccount?.id,
                    githubConnectionID: repo.githubConnectionID ?? environment.workspaceStore.activeGitHubConnection?.id,
                    executionTarget: .containerWorker
                )
            )
            promptDraft = ""
            selectedTaskID = created.id
            environment.selectedTaskIDForNavigation = created.id
            feedbackMessage = "Task #\(created.displayNumber) dispatched to cloud Antigravity."
            await reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performApproveAndPush(_ task: AgentTask) async {
        do {
            _ = try await environment.taskService.approveVersion(taskID: task.id)
            _ = try await environment.taskService.approveAndPush(taskID: task.id)
            feedbackMessage = "Changes approved and pushed to \(task.featureBranch)."
            await reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct IdentifiableUUID: Identifiable {
    let id: UUID
}
