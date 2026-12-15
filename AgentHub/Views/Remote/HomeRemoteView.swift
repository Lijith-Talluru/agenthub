import SwiftUI

struct HomeRemoteView: View {
    @Bindable var environment: AppEnvironment

    @State private var selectedWorkspaceID: UUID?
    @State private var selectedRepoID: UUID?
    @State private var selectedTaskID: UUID?
    @State private var promptDraft: String = ""
    @State private var speechService = SpeechPromptService()
    @State private var isSubmitting = false
    @State private var isRefreshing = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?

    @State private var isShowingCreateProject = false
    @State private var isShowingNotifications = false
    @State private var isShowingLiveActivities = false
    @State private var isShowingProfileManager = false
    @State private var isShowingConnections = false
    @State private var isShowingCompanion = false
    @State private var isShowingSettings = false
    @State private var isShowingWorkspaceSheet = false

    @State private var previewTaskID: UUID?
    @State private var diffTask: AgentTask?
    @State private var detailTaskID: UUID?
    @State private var isConfirmingPush = false
    @Environment(\.openURL) private var openURL

    private var tasks: [AgentTask] {
        environment.taskService.tasks
    }

    private var workspaces: [CloudWorkspaceRecord] {
        environment.workspaceStore.cloudWorkspaces
    }

    private var primaryWorker: CloudWorkerRecord? {
        environment.workspaceStore.primaryWorker
    }

    private var activeAntigravity: AntigravityAccount? {
        environment.workspaceStore.activeAntigravityAccount
    }

    private var selectedWorkspace: CloudWorkspaceRecord? {
        if let selectedWorkspaceID, let match = workspaces.first(where: { $0.id == selectedWorkspaceID }) {
            return match
        }
        if let repo = selectedRepo,
           let linked = workspaces.first(where: { $0.repositoryID == repo.id }) {
            return linked
        }
        if let activeTaskPath = activeTask?.localWorkspacePath ?? activeTask?.acpCwd,
           let matchedByPath = workspaces.first(where: { $0.workspacePath.caseInsensitiveCompare(activeTaskPath) == .orderedSame }) {
            return matchedByPath
        }
        return workspaces.first
    }

    private var selectedRepo: RepositoryProject? {
        if let selectedRepoID, let found = environment.repositories.first(where: { $0.id == selectedRepoID }) {
            return found
        }
        if let wsRepoID = selectedWorkspaceID.flatMap({ id in workspaces.first(where: { $0.id == id })?.repositoryID }),
           let matchedRepo = environment.repositories.first(where: { $0.id == wsRepoID }) {
            return matchedRepo
        }
        return environment.repositories.first
    }

    private var hasTargetProject: Bool {
        selectedWorkspace != nil || selectedRepo != nil
    }

    private var activeTask: AgentTask? {
        if let id = selectedTaskID ?? environment.selectedTaskIDForNavigation,
           let match = tasks.first(where: { $0.id == id }) {
            return match
        }
        if let ws = selectedWorkspace,
           let wsTask = tasks.first(where: { $0.localWorkspaceID == ws.id || $0.repositoryName == ws.displayName }) {
            return wsTask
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

    var body: some View {
        SakuraScreenScaffold(topHeight: 205, topOpacity: 0.48, bottomHeight: 130) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    homeHeader

                    if environment.remoteControlStore.pendingPermissionsCount > 0 {
                        pendingPermissionBanner
                    }

                    if let feedbackMessage {
                        statusBanner(feedbackMessage, isError: false)
                    }
                    if let errorMessage {
                        statusBanner(errorMessage, isError: true)
                    }

                    executionHostCard
                    currentProjectCard
                    promptComposerCard
                    activeSessionCard
                    currentlyWorkingOnCard
                    liveActivityCard
                    livePreviewCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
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
        .sheet(isPresented: $isShowingSettings) {
            NavigationStack {
                SettingsView(viewModel: SettingsViewModel(environment: environment))
            }
        }
        .sheet(isPresented: $isShowingWorkspaceSheet) {
            NavigationStack {
                workspaceDirectorySheet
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

    // MARK: - Header & Secondary Account Menu

    private var homeHeader: some View {
        HStack(alignment: .center, spacing: 10) {
            Image("AppMascotLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(AppTheme.softGold.opacity(0.75), lineWidth: 1.2)
                )
                .accessibilityLabel("Spark emblem")

            VStack(alignment: .leading, spacing: 2) {
                Text("SparkFlow")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Text("Hello, \(developerDisplayName) · \(environment.workspaceStore.activeProfile?.name ?? "Workspace")")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                isShowingNotifications = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bell")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.9), in: Circle())
                        .overlay(Circle().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))

                    if environment.notificationStore.unreadCount > 0 || environment.remoteControlStore.pendingPermissionsCount > 0 {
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

            Section("Accounts & Settings") {
                Button("Workspace Accounts (Antigravity & GitHub)…", systemImage: "person.badge.key") {
                    isShowingConnections = true
                }
                Button("Manage Workspace Profiles…", systemImage: "person.2.crop.square.stack") {
                    isShowingProfileManager = true
                }
                Button("Desktop Companion Sync…", systemImage: "laptopcomputer") {
                    isShowingCompanion = true
                }
                Button("Live Activities…", systemImage: "waveform.path") {
                    isShowingLiveActivities = true
                }
                Button("App Settings…", systemImage: "gearshape") {
                    isShowingSettings = true
                }
            }

            Divider()

            Button("Refresh Now", systemImage: "arrow.clockwise") {
                Task { await reloadAll() }
            }
            Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                Task { await environment.signOutAll() }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 13, weight: .semibold))
                Text(environment.workspaceStore.activeProfile?.name ?? "Accounts")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.92), in: Capsule())
            .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
        }
        .accessibilityLabel("Accounts and settings menu")
    }

    // MARK: - 1. Execution Host

    private var executionHostCard: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let worker = primaryWorker
            let ageSeconds = worker.map { max(0, Int(context.date.timeIntervalSince($0.lastHeartbeatAt))) } ?? 0
            let isLive = worker.map { ($0.status == "online" || $0.status == "busy") && ageSeconds < 120 } ?? false
            let statusLabel: String = {
                guard let worker else { return "Not Registered" }
                if !isLive { return "Offline" }
                return worker.status == "busy" ? "Busy" : "Online"
            }()
            let statusColor: Color = {
                if !isLive { return AppTheme.mutedVermilion }
                return primaryWorker?.status == "busy" ? AppTheme.fujiBlue : AppTheme.sakuraSuccess
            }()

            SectionCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Label("Execution Host", systemImage: "desktopcomputer")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        HStack(spacing: 5) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 7, height: 7)
                            Text(statusLabel)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(statusColor)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(statusColor.opacity(0.14), in: Capsule())
                    }

                    if let worker {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(worker.name)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text(hostMetadataLine(worker, ageSeconds: ageSeconds, isLive: isLive))
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            Spacer()
                            if let acct = activeAntigravity {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(acct.accountIdentity)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                        .lineLimit(1)
                                    Text(acct.authStatus == .connected ? "Google OAuth Ready" : acct.authStatus.displayLabel)
                                        .font(.caption2)
                                        .foregroundStyle(acct.authStatus == .connected ? AppTheme.sakuraSuccess : AppTheme.mutedVermilion)
                                }
                            }
                        }

                        if !isLive || activeAntigravity?.authStatus != .connected {
                            HStack {
                                Text(!isLive ? "Worker heartbeat timed out. Confirm your laptop is awake and windows-host.mjs is running." : "Antigravity account needs validation.")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.mutedVermilion)
                                Spacer()
                                Button("Reconnect") {
                                    Task {
                                        if let acct = activeAntigravity {
                                            _ = try? await environment.workspaceStore.validateAntigravity(accountID: acct.id)
                                        }
                                        await reloadAll()
                                    }
                                }
                                .font(.caption2.weight(.bold))
                                .buttonStyle(.bordered)
                            }
                        }
                    } else {
                        HStack {
                            Text("Start windows-host.mjs on your Windows laptop to register your Antigravity ACP host.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                            Spacer()
                            Button("Refresh") {
                                Task { await reloadAll() }
                            }
                            .font(.caption2.weight(.semibold))
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
    }

    private func hostMetadataLine(_ worker: CloudWorkerRecord, ageSeconds: Int, isLive: Bool) -> String {
        let runner = worker.capabilities?.runner?.uppercased() ?? "ACP"
        let platform = worker.capabilities?.platform ?? worker.workerKind
        let heartbeatText = formatRelativeSeconds(ageSeconds)
        return isLive
            ? "\(runner) · \(platform) · Heartbeat \(heartbeatText)"
            : "\(runner) · \(platform) · Last seen \(heartbeatText)"
    }

    // MARK: - 2. Current Project / Local Workspace (GitHub Optional)

    private var currentProjectCard: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Current Project", systemImage: "folder.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()

                    Button("All (\(max(workspaces.count, environment.repositories.count)))") {
                        isShowingWorkspaceSheet = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)

                    Button {
                        isShowingCreateProject = true
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.inkBlack)
                    }
                    .accessibilityLabel("Create new project")
                }

                if let ws = selectedWorkspace {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .center) {
                            projectSelectorMenu(currentLabel: ws.displayName)
                            Spacer()
                            if let fw = ws.framework, !fw.isEmpty {
                                Text(fw)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(AppTheme.subtleSurface, in: Capsule())
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            Text(ws.isDirty == true ? "Modified" : "Clean")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background((ws.isDirty == true ? AppTheme.warningSoft : AppTheme.successSoft), in: Capsule())
                                .foregroundStyle(ws.isDirty == true ? AppTheme.warning : AppTheme.sakuraSuccess)
                        }

                        Text(ws.workspacePath)
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(2)

                        HStack(spacing: 10) {
                            Label(ws.currentBranch, systemImage: "arrow.triangle.branch")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(AppTheme.textPrimary)

                            if let remote = ws.gitRemoteURL, !remote.isEmpty {
                                Label("Git Remote", systemImage: "link")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.fujiBlue)
                            } else {
                                Text("Local Workspace (GitHub optional)")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                        }
                    }
                } else if let repo = selectedRepo {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            projectSelectorMenu(currentLabel: repo.fullName)
                            Spacer()
                            Text(repo.framework.rawValue)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.subtleSurface, in: Capsule())
                        }
                        Label(repo.defaultBranch, systemImage: "arrow.triangle.branch")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                } else {
                    HStack {
                        Text("No local workspaces discovered yet on your Windows host. Ensure windows-host.mjs is running or create a new project.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                    }
                }
            }
        }
    }

    private func projectSelectorMenu(currentLabel: String) -> some View {
        Menu {
            if !workspaces.isEmpty {
                Section("Windows Local Workspaces") {
                    ForEach(workspaces) { ws in
                        Button {
                            selectedWorkspaceID = ws.id
                            if let linkedRepoID = ws.repositoryID {
                                selectedRepoID = linkedRepoID
                            }
                        } label: {
                            HStack {
                                Text("\(ws.displayName) (\(ws.currentBranch))")
                                if ws.id == selectedWorkspace?.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }
            if !environment.repositories.isEmpty {
                Section("GitHub Repositories") {
                    ForEach(environment.repositories) { repo in
                        Button {
                            selectedRepoID = repo.id
                            selectedWorkspaceID = workspaces.first(where: { $0.repositoryID == repo.id })?.id
                        } label: {
                            HStack {
                                Text(repo.fullName)
                                if repo.id == selectedRepo?.id && selectedWorkspace == nil {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(currentLabel)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(AppTheme.textMuted)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Prompt Composer (Primary Action)

    private var promptComposerCard: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Send Coding Instruction")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Text("Antigravity ACP")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.mutedVermilion)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AppTheme.softBlush, in: Capsule())
                }

                TextField(
                    selectedWorkspace != nil
                        ? "Tell Antigravity what to inspect or build in \(selectedWorkspace!.displayName)…"
                        : "Select a workspace or repository above…",
                    text: $promptDraft,
                    axis: .vertical
                )
                .lineLimit(2...5)
                .font(.subheadline)
                .padding(12)
                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 10) {
                    Button {
                        Task {
                            await speechService.toggleRecording { transcript in
                                promptDraft = transcript
                            }
                        }
                    } label: {
                        Label(speechService.isRecording ? "Stop" : "Voice", systemImage: speechService.isRecording ? "stop.circle.fill" : "mic.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(speechService.isRecording ? AppTheme.mutedVermilion : AppTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(AppTheme.subtleSurface, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    InkPillButton(
                        title: isSubmitting ? "Dispatching…" : "Run in Antigravity",
                        trailingSymbol: "arrow.up.circle.fill",
                        isDisabled: !hasTargetProject || promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmitting
                    ) {
                        Task { await submitPromptFromHome() }
                    }
                }

                if let speechErr = speechService.errorMessage {
                    Text(speechErr)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.danger)
                }
            }
        }
    }

    // MARK: - 4. Active Session

    private var activeSessionCard: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Active Session", systemImage: "sparkles")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    if let task = activeTask {
                        StatusBadge(status: task.status, compact: true)
                    } else {
                        Text("Idle")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }

                if let task = activeTask {
                    Text("#\(task.displayNumber) · \(task.title)")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(2)

                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let elapsed = max(0, Int(ctx.date.timeIntervalSince(task.createdAt)))
                        HStack(spacing: 8) {
                            Text("Started \(task.createdAt.formatted(date: .omitted, time: .shortened))")
                            Text("·")
                            Text("Elapsed \(formatElapsed(elapsed))")
                            if let sessionID = task.antigravitySessionID {
                                Text("·")
                                Text("ACP \(String(sessionID.prefix(8)))")
                                    .font(.caption2.monospaced())
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                    }

                    if let path = task.acpCwd ?? task.localWorkspacePath {
                        Text(path)
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textMuted)
                            .lineLimit(1)
                    }

                    ProgressView(value: min(max(task.progress, 0), 1))
                        .tint(task.status == .failed ? AppTheme.mutedVermilion : AppTheme.inkButton)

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

                        Button("Inspect Session") {
                            detailTaskID = task.id
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)

                        if !task.changedFiles.isEmpty {
                            Button("Diffs (\(task.changedFiles.count))") {
                                diffTask = task
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        }

                        if task.status == .reviewRequired && task.githubConnectionID != nil {
                            Button("Push Branch") {
                                isConfirmingPush = true
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.sakuraSuccess)
                        }
                    }
                } else {
                    Text("No active Antigravity task right now. Send an instruction above to start a remote ACP session.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
    }

    // MARK: - 5. Currently Working On (Honest Real-Time File Visibility)

    private var currentlyWorkingOnCard: some View {
        let ws = selectedWorkspace
        let changedSummary = ws?.changedFilesSummary ?? []
        let recentEvents = ws?.recentFileEvents ?? []

        return SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Currently Working On", systemImage: "doc.text.magnifyingglass")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    if let ts = ws?.lastAgentAt ?? ws?.recentlyModifiedAt {
                        Text(ts.formatted(date: .omitted, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }

                // Explicit distinction between Active Editor, Last Agent File, and Recently Modified File
                VStack(alignment: .leading, spacing: 7) {
                    fileSignalRow(
                        label: "Active Editor Tab",
                        value: ws?.activeEditorFile ?? "Unavailable — Antigravity ACP/CLI does not expose focused IDE tab",
                        isAvailable: ws?.activeEditorFile != nil
                    )

                    fileSignalRow(
                        label: "Last Agent-Accessed File",
                        value: ws?.lastAgentFile.map { file in
                            let act = ws?.lastAgentAction ?? "accessed"
                            return "\(file) (\(act))"
                        } ?? "No agent file access recorded yet",
                        isAvailable: ws?.lastAgentFile != nil
                    )

                    fileSignalRow(
                        label: "Recently Modified File",
                        value: ws?.recentlyModifiedFile ?? "No recent file modification detected",
                        isAvailable: ws?.recentlyModifiedFile != nil
                    )
                }

                if !recentEvents.isEmpty {
                    Divider()
                    Text("Recent File Activity")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)

                    ForEach(recentEvents.prefix(5)) { evt in
                        HStack(spacing: 8) {
                            Text(evt.action.uppercased())
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(evt.source == "acp" ? AppTheme.softBlush : AppTheme.subtleSurface, in: Capsule())
                                .foregroundStyle(evt.source == "acp" ? AppTheme.mutedVermilion : AppTheme.textSecondary)
                            Text(evt.filePath)
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(evt.source)
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textMuted)
                        }
                    }
                } else if !changedSummary.isEmpty {
                    Divider()
                    Text("Git Working Tree Changes (\(changedSummary.count))")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)

                    ForEach(changedSummary.prefix(5)) { item in
                        HStack(spacing: 8) {
                            Text(item.status)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(AppTheme.mutedVermilion)
                            Text(item.path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                }
            }
        }
    }

    private func fileSignalRow(label: String, value: String, isAvailable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.textMuted)
            Text(value)
                .font(isAvailable ? .caption.monospaced() : .caption2)
                .foregroundStyle(isAvailable ? AppTheme.textPrimary : AppTheme.textSecondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - 6. Live Activity (ACP Plans, Tool Calls, Terminal Output, Errors)

    private var liveActivityCard: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Live Activity", systemImage: "terminal")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    if let task = activeTask {
                        Button("Full Logs") {
                            detailTaskID = task.id
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.mutedVermilion)
                    }
                }

                if let task = activeTask, !task.logs.isEmpty {
                    ForEach(task.logs.suffix(6).reversed()) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Text(entry.entryKind.rawValue.uppercased())
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(logBadgeColor(entry.severity).opacity(0.14), in: Capsule())
                                .foregroundStyle(logBadgeColor(entry.severity))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.message)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(3)
                                Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                        }
                    }
                } else {
                    Text("ACP plans, tool calls, terminal output, and errors will stream here automatically when a task runs.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
        }
    }

    // MARK: - 7. Live Preview (Strictly Verified Non-Localhost HTTPS URLs Only)

    private var livePreviewCard: some View {
        let verifiedTaskURL = activeTask?.preview?.url.flatMap { url -> URL? in
            guard url.scheme?.lowercased() == "https",
                  let host = url.host?.lowercased(),
                  !["localhost", "127.0.0.1", "0.0.0.0", "::1"].contains(host),
                  !host.hasSuffix(".local") else { return nil }
            return url
        }
        let previewURL = verifiedTaskURL ?? selectedWorkspace?.verifiedPreviewURL

        return SectionCard(padding: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("Live Preview", systemImage: "safari")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)

                    if let previewURL {
                        Text(previewURL.absoluteString)
                            .font(.caption.monospaced())
                            .foregroundStyle(AppTheme.fujiBlue)
                            .lineLimit(1)
                    } else if let buildErr = activeTask?.preview?.buildErrorMessage, !buildErr.isEmpty {
                        Text(buildErr)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(2)
                    } else {
                        Text("Unavailable — no verified HTTPS preview deployment active for this project.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                Spacer()

                if let previewURL {
                    Button("Open") {
                        if let task = activeTask, task.preview?.url != nil {
                            previewTaskID = task.id
                        } else {
                            openURL(previewURL)
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.inkButton)
                }
            }
        }
    }

    // MARK: - Workspace Directory Sheet

    private var workspaceDirectorySheet: some View {
        List {
            if !workspaces.isEmpty {
                Section("Discovered Windows Workspaces") {
                    ForEach(workspaces) { ws in
                        Button {
                            selectedWorkspaceID = ws.id
                            if let linkedRepo = ws.repositoryID {
                                selectedRepoID = linkedRepo
                            }
                            isShowingWorkspaceSheet = false
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(ws.displayName)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Spacer()
                                    if ws.id == selectedWorkspace?.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(AppTheme.sakuraSuccess)
                                    }
                                }
                                Text(ws.workspacePath)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AppTheme.textSecondary)
                                HStack(spacing: 10) {
                                    Label(ws.currentBranch, systemImage: "arrow.triangle.branch")
                                    if let fw = ws.framework {
                                        Text(fw)
                                    }
                                    Text(ws.isDirty == true ? "Uncommitted changes" : "Clean")
                                        .foregroundStyle(ws.isDirty == true ? AppTheme.warning : AppTheme.sakuraSuccess)
                                }
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textMuted)
                            }
                        }
                    }
                }
            }

            if !environment.repositories.isEmpty {
                Section("Connected GitHub Repositories") {
                    ForEach(environment.repositories) { repo in
                        Button {
                            selectedRepoID = repo.id
                            selectedWorkspaceID = workspaces.first(where: { $0.repositoryID == repo.id })?.id
                            isShowingWorkspaceSheet = false
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(repo.fullName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("\(repo.framework.rawValue) · \(repo.defaultBranch)")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                        }
                    }
                }
            }

            Section {
                Button("Create New GitHub Project", systemImage: "folder.badge.plus") {
                    isShowingWorkspaceSheet = false
                    isShowingCreateProject = true
                }
                Button("Manage GitHub & Antigravity Connections", systemImage: "link") {
                    isShowingWorkspaceSheet = false
                    isShowingConnections = true
                }
            }
        }
        .navigationTitle("Projects & Workspaces")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { isShowingWorkspaceSheet = false }
            }
        }
    }

    // MARK: - Helpers & Actions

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
                    Text("Tap to inspect command and Approve or Reject.")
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

    private func logBadgeColor(_ severity: LogSeverity) -> Color {
        switch severity {
        case .pass: return AppTheme.sakuraSuccess
        case .warning: return AppTheme.warning
        case .error: return AppTheme.mutedVermilion
        case .step: return AppTheme.fujiBlue
        case .info: return AppTheme.textSecondary
        }
    }

    private func formatRelativeSeconds(_ seconds: Int) -> String {
        if seconds < 5 { return "just now" }
        if seconds < 60 { return "\(seconds)s ago" }
        let mins = seconds / 60
        if mins < 60 { return "\(mins)m ago" }
        return "\(mins / 60)h ago"
    }

    private func formatElapsed(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return mins > 0 ? "\(mins)m \(secs)s" : "\(secs)s"
    }

    private func reloadAll() async {
        isRefreshing = true
        defer { isRefreshing = false }
        await environment.reloadActiveWorkspaceData()
    }

    private func submitPromptFromHome() async {
        guard hasTargetProject else { return }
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
                    repository: selectedRepo,
                    localWorkspace: selectedWorkspace,
                    providerKind: .antigravitySDK,
                    selectedModel: "agy-pro-default",
                    prompt: trimmed,
                    baseBranch: selectedWorkspace?.currentBranch ?? selectedRepo?.defaultBranch ?? "main",
                    autoFallbackEnabled: false,
                    workspaceProfileID: environment.workspaceStore.activeProfile?.id,
                    antigravityAccountID: environment.workspaceStore.activeAntigravityAccount?.id,
                    githubConnectionID: selectedRepo?.githubConnectionID ?? environment.workspaceStore.activeGitHubConnection?.id,
                    executionTarget: .containerWorker
                )
            )
            promptDraft = ""
            selectedTaskID = created.id
            environment.selectedTaskIDForNavigation = created.id
            feedbackMessage = "Task #\(created.displayNumber) dispatched to \(primaryWorker?.name ?? "Antigravity ACP")."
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
