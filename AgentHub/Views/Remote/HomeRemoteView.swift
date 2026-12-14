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

    @State private var isShowingNewTask = false
    @State private var isShowingCreateProject = false
    @State private var isShowingNotifications = false
    @State private var isShowingLiveActivities = false
    @State private var isShowingPendingApprovals = false
    @State private var isShowingProfileManager = false
    @State private var isShowingConnections = false
    @State private var isShowingCompanion = false

    @State private var previewTaskID: UUID?
    @State private var diffTask: AgentTask?
    @State private var detailTaskID: UUID?
    @State private var isConfirmingPush = false

    private var tasks: [AgentTask] {
        environment.taskService.tasks
    }

    private var activeCount: Int {
        tasks.filter { $0.status.isActiveExecution }.count
    }

    private var completedCount: Int {
        tasks.filter { $0.status == .completed || $0.status == .prCreated || $0.status == .reviewRequired }.count
    }

    private var failedCount: Int {
        tasks.filter { $0.status == .failed }.count
    }

    private var pendingApprovalsCount: Int {
        tasks.filter { $0.status == .reviewRequired }.count + environment.remoteControlStore.pendingPermissionsCount
    }

    private var selectedRepo: RepositoryProject? {
        if let selectedRepoID, let found = environment.repositories.first(where: { $0.id == selectedRepoID }) {
            return found
        }
        return environment.repositories.first
    }

    private var activeTask: AgentTask? {
        if let id = selectedTaskID ?? environment.selectedTaskIDForNavigation,
           let match = tasks.first(where: { $0.id == id }) {
            return match
        }
        if let repo = selectedRepo,
           let repoTask = tasks.first(where: { $0.repositoryID == repo.id }) {
            return repoTask
        }
        return tasks.first
    }

    private var developerDisplayName: String {
        if let email = environment.supabaseClient.currentSession?.email,
           let prefix = email.split(separator: "@").first,
           !prefix.isEmpty {
            return String(prefix).capitalized
        }
        return "Developer"
    }

    private var isCloudWorkerOnline: Bool {
        !environment.workspaceStore.onlineWorkers.isEmpty
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 220, topOpacity: 0.56, bottomHeight: 145) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    homeHeader
                    statsRow
                    primaryActionButtons
                    quickAccessStrip

                    if environment.remoteControlStore.pendingPermissionsCount > 0 {
                        pendingPermissionBanner
                    }

                    if let feedbackMessage {
                        statusBanner(feedbackMessage, isError: false)
                    }
                    if let errorMessage {
                        statusBanner(errorMessage, isError: true)
                    }

                    projectAndPromptSection

                    if let task = activeTask {
                        activeSessionCard(task)
                        livePreviewCard(task)
                    }

                    recentActivitySection
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .refreshable {
                await reloadAll()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $isShowingNewTask) {
            NavigationStack {
                NewTaskView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingCreateProject) {
            NavigationStack {
                CreateNewProjectView(environment: environment) { created in
                    selectedRepoID = created.repository.id
                    selectedTaskID = created.task.id
                    Task { await reloadAll() }
                }
            }
        }
        .sheet(isPresented: $isShowingNotifications) {
            NavigationStack {
                NotificationCenterView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingLiveActivities) {
            NavigationStack {
                ActiveLiveTasksView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingPendingApprovals) {
            NavigationStack {
                PendingApprovalsView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingProfileManager) {
            ProfileSelectionView(environment: environment, allowDismiss: true)
        }
        .sheet(isPresented: $isShowingConnections) {
            NavigationStack {
                AccountConnectionsView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingCompanion) {
            NavigationStack {
                DesktopCompanionStatusView(environment: environment)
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
            Text("Changes push strictly to the task feature branch. Merging into main requires your explicit GitHub approval.")
        }
        .task {
            await reloadAll()
        }
    }

    // MARK: - Header with Integrated Account / Workspace Menu (No Floating Bottom Bar)

    private var homeHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            Image("AppMascotLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AppTheme.softGold.opacity(0.65), lineWidth: 1.2)
                )
                .accessibilityLabel("Spark golden retriever emblem")

            VStack(alignment: .leading, spacing: 2) {
                Text("Hello, \(developerDisplayName)")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Circle()
                        .fill(isCloudWorkerOnline ? AppTheme.sakuraSuccess : AppTheme.sakuraAmber)
                        .frame(width: 7, height: 7)
                    Text(isCloudWorkerOnline ? "Cloud Antigravity Ready" : "Cloud VM Offline")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }

            Spacer(minLength: 8)

            Button {
                isShowingNotifications = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bell")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.88), in: Circle())
                        .overlay(Circle().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))

                    if environment.notificationStore.unreadCount > 0 || pendingApprovalsCount > 0 {
                        Circle()
                            .fill(AppTheme.mutedVermilion)
                            .frame(width: 8, height: 8)
                            .offset(x: -1, y: 1)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Notifications")

            accountMenu
        }
        .padding(.bottom, 2)
    }

    private var accountMenu: some View {
        Menu {
            if !environment.workspaceStore.profiles.isEmpty {
                Section("Switch Workspace Profile") {
                    ForEach(environment.workspaceStore.profiles) { profile in
                        Button {
                            Task { await environment.selectWorkspaceProfile(profile) }
                        } label: {
                            HStack {
                                Text(profile.name)
                                if profile.id == environment.workspaceStore.activeProfile?.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }

            Section("Workspace & Cloud") {
                Button("Manage Workspaces…", systemImage: "person.2.crop.square.stack") {
                    isShowingProfileManager = true
                }
                Button("Antigravity & GitHub…", systemImage: "link") {
                    isShowingConnections = true
                }
                Button("Desktop Companion Sync…", systemImage: "laptopcomputer") {
                    isShowingCompanion = true
                }
                Button("Refresh Workspace", systemImage: "arrow.clockwise") {
                    Task { await reloadAll() }
                }
            }

            Divider()

            Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                Task { await environment.signOutAll() }
            }
        } label: {
            HStack(spacing: 5) {
                Text(environment.workspaceStore.activeProfile?.name ?? "Workspace")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
        }
        .accessibilityLabel("Account and workspace menu")
    }

    // MARK: - Compact Statistics Row

    private var statsRow: some View {
        HStack(spacing: 10) {
            StatPastelTileView(
                count: activeCount,
                label: "Active",
                systemImage: "play.fill",
                tint: AppTheme.fujiBlue,
                background: AppTheme.accentSoft
            )
            .onTapGesture { isShowingLiveActivities = true }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Active tasks: \(activeCount)")

            StatPastelTileView(
                count: completedCount,
                label: "Completed",
                systemImage: "checkmark",
                tint: AppTheme.sakuraSuccess,
                background: AppTheme.successSoft
            )
            .onTapGesture { environment.selectedTab = .prompts }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Completed tasks: \(completedCount)")

            StatPastelTileView(
                count: failedCount,
                label: "Failed",
                systemImage: "exclamationmark",
                tint: AppTheme.mutedVermilion,
                background: AppTheme.dangerSoft
            )
            .onTapGesture { environment.selectedTab = .prompts }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Failed tasks: \(failedCount)")
        }
    }

    // MARK: - Primary & Secondary CTAs (Consistent Dimensions)

    private var primaryActionButtons: some View {
        VStack(spacing: 10) {
            InkPillButton(title: "New Task", trailingSymbol: "sparkles") {
                isShowingNewTask = true
            }
            .accessibilityLabel("New Task")

            Button {
                isShowingCreateProject = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Create New Project on GitHub")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(AppTheme.inkBlack)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.white.opacity(0.95), in: Capsule())
                .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Create New Project on GitHub")
        }
    }

    // MARK: - Compact Quick Access Strip

    private var quickAccessStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                quickPill(
                    title: "Approvals (\(pendingApprovalsCount))",
                    systemImage: "checkmark.shield",
                    tint: AppTheme.mutedVermilion
                ) {
                    if environment.remoteControlStore.pendingPermissionsCount > 0 {
                        environment.selectedTab = .permissions
                    } else {
                        isShowingPendingApprovals = true
                    }
                }

                quickPill(
                    title: usageSummaryTitle,
                    systemImage: "gauge.with.dots.needle.33percent",
                    tint: AppTheme.softGold
                ) {
                    environment.selectedTab = .usage
                }

                quickPill(
                    title: "Live Activities",
                    systemImage: "waveform.path",
                    tint: AppTheme.fujiBlue
                ) {
                    isShowingLiveActivities = true
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var usageSummaryTitle: String {
        if let pct = environment.aiUsageStore.antigravityUsage.verifiedPercentage {
            return "AI Usage \(pct)%"
        }
        return "AI Usage"
    }

    private func quickPill(title: String, systemImage: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var pendingPermissionBanner: some View {
        Button {
            environment.selectedTab = .permissions
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(environment.remoteControlStore.pendingPermissionsCount) Permission Request(s) Waiting")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Tap to review exact command and ACCEPT or REJECT.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.mutedVermilion)
            }
            .padding(12)
            .background(AppTheme.softBlush, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(AppTheme.sakuraPink.opacity(0.6), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Compact Project & Direct Cloud Prompt Composer

    private var projectAndPromptSection: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if environment.repositories.isEmpty {
                        Text("No GitHub repository synced")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                    } else {
                        Menu {
                            ForEach(environment.repositories) { repo in
                                Button(repo.fullName) {
                                    selectedRepoID = repo.id
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "folder.fill")
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.mutedVermilion)
                                Text(selectedRepo?.fullName ?? "Select Repository")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Button {
                        Task { await syncRepositories() }
                    } label: {
                        Label("Sync", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sync GitHub repositories")
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Send quick instruction to Antigravity…", text: $promptDraft, axis: .vertical)
                        .lineLimit(1...4)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button {
                        Task {
                            await speechService.toggleRecording { transcript in
                                promptDraft = transcript
                            }
                        }
                    } label: {
                        Image(systemName: speechService.isRecording ? "stop.circle.fill" : "mic.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(speechService.isRecording ? AppTheme.mutedVermilion : AppTheme.textSecondary)
                            .frame(width: 36, height: 36)
                            .background(AppTheme.subtleSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(speechService.isRecording ? "Stop voice input" : "Voice input")

                    Button {
                        Task { await submitPromptFromHome() }
                    } label: {
                        Image(systemName: isSubmitting ? "hourglass" : "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(
                                (selectedRepo == nil || promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
                                    ? AppTheme.textMuted
                                    : AppTheme.inkButton,
                                in: Circle()
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedRepo == nil || promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting)
                    .accessibilityLabel("Send prompt to Antigravity")
                }

                if let speechErr = speechService.errorMessage {
                    Text(speechErr)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.danger)
                }
            }
        }
    }

    // MARK: - Active Session & Live Preview

    private func activeSessionCard(_ task: AgentTask) -> some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Active Session")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    StatusBadge(status: task.status, compact: true)
                }

                Text("#\(task.displayNumber) · \(task.title)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(2)

                Text("\(task.repositoryName) · \(task.featureBranch)")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)

                if let explanation = task.agentExplanation, !explanation.isEmpty {
                    Text(explanation)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(3)
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let err = task.errorMessage, !err.isEmpty {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(AppTheme.mutedVermilion)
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

                    Button("Details") {
                        detailTaskID = task.id
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)

                    if task.status == .reviewRequired {
                        Button("Approve") {
                            isConfirmingPush = true
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.sakuraSuccess)
                    }
                }
            }
        }
    }

    private func livePreviewCard(_ task: AgentTask) -> some View {
        let isNativeIOS = selectedRepo?.framework == .swift || task.preview?.framework == .swift
        return SectionCard(padding: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isNativeIOS ? "iOS Build & Tests" : "Live Cloud Preview")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)

                    if isNativeIOS {
                        Text(task.preview?.buildErrorMessage ?? "Native iOS build & test status synced from worker.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(2)
                    } else if let preview = task.preview, let url = preview.url {
                        Text(url.absoluteString)
                            .font(.caption.monospaced())
                            .foregroundStyle(AppTheme.accent)
                            .lineLimit(1)
                    } else if let buildErr = task.preview?.buildErrorMessage {
                        Text(buildErr)
                            .font(.caption)
                            .foregroundStyle(AppTheme.mutedVermilion)
                            .lineLimit(2)
                    } else {
                        Text("Cloud preview URL will appear once deployed.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                Spacer()

                if !isNativeIOS, task.preview?.url != nil {
                    Button {
                        previewTaskID = task.id
                    } label: {
                        Label("Open", systemImage: "safari")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.inkButton)
                }
            }
        }
    }

    // MARK: - Recent Activity (Clean Compact Spark Empty State)

    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent Activity")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                if !tasks.isEmpty {
                    Button("See all") {
                        environment.selectedTab = .prompts
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)
                }
            }

            if tasks.isEmpty {
                SectionCard(padding: 14) {
                    HStack(spacing: 12) {
                        Image("AppMascotLogo")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 38, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(AppTheme.softGold.opacity(0.6), lineWidth: 1)
                            )

                        VStack(alignment: .leading, spacing: 3) {
                            Text("No recent activity yet")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("Start a New Task or send a prompt above to track live Antigravity edits and previews.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(tasks.prefix(4)) { task in
                        Button {
                            detailTaskID = task.id
                        } label: {
                            TaskSummaryRowView(task: task)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func statusBanner(_ text: String, isError: Bool) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(isError ? AppTheme.mutedVermilion : AppTheme.success)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isError ? AppTheme.dangerSoft : AppTheme.successSoft,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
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
            feedbackMessage = "Approved and pushed changes to \(task.featureBranch)."
            await reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct IdentifiableUUID: Identifiable {
    let id: UUID
}
