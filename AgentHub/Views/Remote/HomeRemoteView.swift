import SwiftUI

struct HomeRemoteView: View {
    @Bindable var environment: AppEnvironment

    @State private var selectedWorkspaceID: UUID?
    @State private var selectedTaskID: UUID?
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?

    @State private var isShowingNotifications = false
    @State private var isShowingCreateProject = false
    @State private var isShowingConnections = false
    @State private var isShowingCompanion = false
    @State private var isShowingProfileManager = false
    @State private var isShowingUsageSheet = false
    @State private var isShowingHostDetails = false
    @State private var isShowingWorkspacePickerForControlRoom = false
    @State private var controlRoomTargetID: UUID?

    @State private var previewTaskID: UUID?
    @State private var detailTaskID: UUID?
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme

    private var tasks: [AgentTask] {
        environment.taskService.tasks
    }

    private var workspaces: [CloudWorkspaceRecord] {
        environment.workspaceStore.cloudWorkspaces
    }

    private var liveWorkspaces: [CloudWorkspaceRecord] {
        workspaces
            .filter { $0.isEffectivelyLiveOpen }
            .sorted { lhs, rhs in
                if (lhs.isFocusedWindow == true) != (rhs.isFocusedWindow == true) {
                    return lhs.isFocusedWindow == true
                }
                return lhs.lastActiveAt > rhs.lastActiveAt
            }
    }

    private var primaryWorker: CloudWorkerRecord? {
        environment.workspaceStore.primaryWorker
    }

    private var activeAntigravity: AntigravityAccount? {
        environment.workspaceStore.activeAntigravityAccount
    }

    private var selectedWorkspace: CloudWorkspaceRecord? {
        if let targetID = selectedWorkspaceID ?? environment.selectedWorkspaceID,
           let match = workspaces.first(where: { $0.id == targetID }) {
            return match
        }
        if let focused = liveWorkspaces.first(where: { $0.isFocusedWindow == true }) ?? liveWorkspaces.first {
            return focused
        }
        return workspaces.first
    }

    private var developerDisplayName: String {
        if let email = environment.supabaseClient.currentSession?.email,
           let prefix = email.split(separator: "@").first,
           !prefix.isEmpty {
            return String(prefix).capitalized
        }
        return environment.workspaceStore.activeProfile?.name ?? "Developer"
    }

    private var timeOfDayGreeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good Morning,"
        case 12..<17: return "Good Afternoon,"
        default: return "Good Evening,"
        }
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 335, topOpacity: 0.94, bottomHeight: 140) {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    homeHeader
                    greetingAndStatusBlock

                    if let feedbackMessage {
                        statusBanner(feedbackMessage, isError: false)
                    }
                    if let errorMessage {
                        statusBanner(errorMessage, isError: true)
                    }

                    liveProjectsCard
                    controlRoomFeatureCard
                    quickActionsStrip

                    if let previewBanner = verifiedPreviewBannerData {
                        livePreviewChipCard(url: previewBanner.url, title: previewBanner.label, taskID: previewBanner.taskID)
                    }

                    recentActivityCard
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 26)
            }
            .refreshable {
                await environment.reloadActiveWorkspaceData()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $controlRoomTargetID) { wsID in
            WorkspaceWindowControlView(environment: environment, workspaceID: wsID)
        }
        .sheet(isPresented: $isShowingNotifications) {
            NavigationStack {
                NotificationCenterView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingCreateProject) {
            NavigationStack {
                CreateNewProjectView(environment: environment) { created in
                    selectedTaskID = created.task.id
                    Task { await environment.reloadActiveWorkspaceData() }
                }
            }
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
        .sheet(isPresented: $isShowingProfileManager) {
            ProfileSelectionView(environment: environment, allowDismiss: true)
        }
        .sheet(isPresented: $isShowingUsageSheet) {
            NavigationStack {
                UsageControlView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingHostDetails) {
            NavigationStack {
                hostStatusDetailSheet
            }
        }
        .sheet(isPresented: $isShowingWorkspacePickerForControlRoom) {
            NavigationStack {
                workspaceControlPickerSheet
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
        .sheet(item: Binding(
            get: { detailTaskID.map { IdentifiableUUID(id: $0) } },
            set: { detailTaskID = $0?.id }
        )) { wrapped in
            NavigationStack {
                TaskDetailView(environment: environment, taskID: wrapped.id)
            }
        }
        .task {
            if selectedWorkspaceID == nil {
                selectedWorkspaceID = environment.selectedWorkspaceID
            }
            await environment.reloadActiveWorkspaceData()
        }
    }

    // MARK: - 1. 1:1 Header (Enso + SparkFlow + Japanese Subtitle + Bell)

    private var homeHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            SakuraEnsoEmblem(size: 52)
                .accessibilityLabel("SparkFlow Sakura emblem")

            VStack(alignment: .leading, spacing: 1) {
                Text("SparkFlow")
                    .font(AppTheme.editorialFont(size: 27, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)

                Text("つながる、もっと。")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary.opacity(0.84))

                Text("Connect • Control • Create")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Spacer(minLength: 6)

            HStack(spacing: 8) {
                accountMenuButton

                Button {
                    isShowingNotifications = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(AppTheme.cardBackground, in: Circle())
                            .overlay(
                                Circle()
                                    .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)

                        if environment.notificationStore.unreadCount > 0 || environment.remoteControlStore.pendingPermissionsCount > 0 {
                            Circle()
                                .fill(AppTheme.vermilionRed)
                                .frame(width: 9, height: 9)
                                .overlay(Circle().stroke(AppTheme.softWhite, lineWidth: 1.4))
                                .offset(x: -1, y: 1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notifications")
            }
        }
        .padding(.top, 4)
    }

    private var accountMenuButton: some View {
        Menu {
            if !environment.workspaceStore.profiles.isEmpty {
                Section("Workspace Profiles") {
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

            Section("Remote Control") {
                Button("Host & Antigravity Status…", systemImage: "desktopcomputer") {
                    isShowingHostDetails = true
                }
                Button("AI Usage & Quotas…", systemImage: "gauge.with.dots.needle.33percent") {
                    isShowingUsageSheet = true
                }
                Button("Workspace Accounts…", systemImage: "person.badge.key") {
                    isShowingConnections = true
                }
                Button("Desktop Companion Sync…", systemImage: "laptopcomputer") {
                    isShowingCompanion = true
                }
                Button("New GitHub Project…", systemImage: "folder.badge.plus") {
                    isShowingCreateProject = true
                }
            }

            Divider()

            Button("Refresh Now", systemImage: "arrow.clockwise") {
                Task { await environment.reloadActiveWorkspaceData() }
            }
        } label: {
            Image("AppMascotLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(AppTheme.mutedGold.opacity(0.82), lineWidth: 1.2)
                )
                .shadow(color: Color.black.opacity(0.06), radius: 5, x: 0, y: 2)
        }
        .accessibilityLabel("Workspace and Spark mascot menu")
    }

    // MARK: - 2. Greeting & Concise Antigravity Readiness

    private var greetingAndStatusBlock: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            let worker = primaryWorker
            let ageSeconds = worker.map { max(0, Int(context.date.timeIntervalSince($0.lastHeartbeatAt))) } ?? 0
            let workerOnline = worker.map { ($0.status == "online" || $0.status == "busy") && ageSeconds < 120 } ?? false
            let agConnected = activeAntigravity?.authStatus == .connected

            let dotColor: Color = {
                if workerOnline && agConnected { return AppTheme.success }
                if workerOnline || agConnected { return AppTheme.mutedGold }
                return AppTheme.vermilionRed
            }()

            let statusText: String = {
                if workerOnline && agConnected, let worker {
                    return "Your Antigravity is ready · \(worker.name)"
                }
                if workerOnline, let worker {
                    return "Host \(worker.name) online · Link Antigravity"
                }
                if worker != nil {
                    return "Windows host offline — tap to check status"
                }
                return "Waiting for Windows host connection"
            }()

            VStack(alignment: .leading, spacing: 3) {
                Text(timeOfDayGreeting)
                    .font(AppTheme.editorialFont(size: 19, weight: .semibold))
                    .foregroundStyle(AppTheme.mutedGold)

                HStack(spacing: 8) {
                    Text(developerDisplayName)
                        .font(AppTheme.editorialFont(size: 32, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    SakuraBlossomMark(size: 24)
                }

                Button {
                    isShowingHostDetails = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 7.5, height: 7.5)
                        Text(statusText)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text("✨")
                            .font(.caption)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(.top, 6)
        }
    }

    // MARK: - 3. Live Projects Section (1:1 Two-Card Showcase over Real Workspaces)

    private var liveProjectsCard: some View {
        let activeList = liveWorkspaces
        let displayList = activeList.isEmpty ? Array(workspaces.prefix(2)) : activeList
        let activeCount = activeList.count
        let headerDotColor: Color = activeCount > 0 ? AppTheme.success : AppTheme.mutedGold

        return SectionCard(padding: 15, goldBorder: activeCount > 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(headerDotColor)
                            .frame(width: 9, height: 9)
                        Text(activeCount == 1 ? "1 Active Project" : "\(activeCount) Active Projects")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                    Spacer()
                    Button {
                        environment.selectedTab = .projects
                    } label: {
                        HStack(spacing: 3) {
                            Text("View All")
                            Image(systemName: "arrow.right")
                                .font(.caption2.weight(.bold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    }
                    .buttonStyle(.plain)
                }

                if displayList.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No Antigravity workspaces discovered yet.")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(AppTheme.textSecondary)
                        HStack(spacing: 10) {
                            Button("Create Project") {
                                isShowingCreateProject = true
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.softWhite)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AppTheme.deepIndigo, in: Capsule())

                            Button("Connect GitHub") {
                                isShowingConnections = true
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AppTheme.subtleSurface, in: Capsule())
                        }
                    }
                    .padding(.vertical, 4)
                } else if displayList.count == 1, let single = displayList.first {
                    projectTileCard(single, compactWidth: false)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(displayList.prefix(6)) { ws in
                                projectTileCard(ws, compactWidth: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private func projectTileCard(_ ws: CloudWorkspaceRecord, compactWidth: Bool) -> some View {
        let pendingCount = environment.remoteControlStore.pendingPermissions(for: ws, tasks: tasks).count
        let latestTask = tasks.first {
            $0.localWorkspaceID == ws.id
            || ($0.windowID == ws.shortWindowID && !ws.shortWindowID.isEmpty)
            || ($0.localWorkspacePath?.caseInsensitiveCompare(ws.workspacePath) == .orderedSame)
        }
        let hasApproval = pendingCount > 0 || latestTask?.status == .waitingPermission || latestTask?.status == .reviewRequired
        let isLive = ws.isEffectivelyLiveOpen

        let badgeTitle: String = {
            if hasApproval { return "Awaiting Approval" }
            if isLive { return "Running" }
            return "Disconnected"
        }()

        let badgeFG: Color = {
            if hasApproval { return AppTheme.mutedGold }
            if isLive { return AppTheme.success }
            return AppTheme.textSecondary
        }()

        let badgeBG: Color = {
            if hasApproval { return AppTheme.warningSoft }
            if isLive { return AppTheme.successSoft }
            return AppTheme.subtleSurface
        }()

        let subtitleLine: String = {
            if let tab = ws.activeEditorFile, !tab.isEmpty {
                return "Tab: \(tab)"
            }
            if let session = ws.sessionIdentifiers.first {
                return session
            }
            if let task = latestTask {
                return task.title
            }
            return "\(ws.shortWindowID) · \(ws.lastActiveAt.formatted(date: .omitted, time: .shortened))"
        }()

        return Button {
            selectedWorkspaceID = ws.id
            environment.selectedWorkspaceID = ws.id
            controlRoomTargetID = ws.id
        } label: {
            HStack(spacing: 10) {
                projectIconTile(ws: ws, isLive: isLive)

                VStack(alignment: .leading, spacing: 5) {
                    Text(ws.displayName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        Image(systemName: hasApproval ? "clock.fill" : "circle.fill")
                            .font(.system(size: hasApproval ? 10 : 6))
                        Text(badgeTitle)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(badgeFG)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(badgeBG, in: Capsule())

                    Text(subtitleLine)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 24, height: 24)
                    .background(AppTheme.subtleSurface, in: Circle())
            }
            .padding(11)
            .frame(width: compactWidth ? 238 : nil, alignment: .leading)
            .frame(maxWidth: compactWidth ? 238 : .infinity, alignment: .leading)
            .background(
                colorScheme == .dark ? AppTheme.nightIndigoCard : AppTheme.softWhite,
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        hasApproval ? AppTheme.mutedGold.opacity(0.65) : AppTheme.hairlineBorder,
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func projectIconTile(ws: CloudWorkspaceRecord, isLive: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(AppTheme.deepIndigo)
                .frame(width: 44, height: 44)
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(AppTheme.mutedGold.opacity(isLive ? 0.55 : 0.2), lineWidth: 1)
                )

            if isLive {
                AntigravityBrandMark(size: 28)
            } else {
                Image(systemName: "globe")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(AppTheme.softWhite.opacity(0.88))
            }
        }
    }

    // MARK: - 4. Control Room Feature Card (Dark Indigo + Gold Halo Sakura + Night Pagoda)

    private var controlRoomFeatureCard: some View {
        Button {
            if let ws = selectedWorkspace {
                controlRoomTargetID = ws.id
            } else if !workspaces.isEmpty {
                isShowingWorkspacePickerForControlRoom = true
            } else {
                isShowingCreateProject = true
            }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.deepIndigo, AppTheme.nightIndigoSurface],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Image("ControlRoomIndigoBg")
                    .resizable()
                    .scaledToFill()
                    .frame(height: 118)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .opacity(0.82)

                // Subtle left fade so text never clashes with silhouette artwork
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.deepIndigo.opacity(0.85), AppTheme.deepIndigo.opacity(0.35), Color.clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                HStack(spacing: 14) {
                    ControlRoomSakuraHalo(size: 68)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Control Room")
                            .font(AppTheme.editorialFont(size: 22, weight: .bold))
                            .foregroundStyle(AppTheme.softWhite)

                        Text("Your Antigravity sessions, under control.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.softWhite.opacity(0.84))
                            .lineLimit(2)

                        if let ws = selectedWorkspace {
                            Text("\(ws.displayName) · \(ws.shortWindowID)")
                                .font(AppTheme.monoFont(size: 10.5))
                                .foregroundStyle(AppTheme.champagneGold)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    ZStack {
                        Circle()
                            .fill(AppTheme.champagneGold)
                            .frame(width: 34, height: 34)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(AppTheme.deepIndigo)
                    }
                    .shadow(color: AppTheme.mutedGold.opacity(0.35), radius: 6, x: 0, y: 2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .frame(minHeight: 116)
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [AppTheme.mutedGold.opacity(0.75), AppTheme.sakuraPink.opacity(0.45), AppTheme.mutedGold.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.15
                    )
            )
            .shadow(color: AppTheme.deepIndigo.opacity(0.24), radius: 14, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Antigravity Control Room")
    }

    // MARK: - 5. Quick Actions Row (4 Square Washi Tiles)

    private var quickActionsStrip: some View {
        let pendingCount = environment.remoteControlStore.pendingPermissionsCount

        return HStack(spacing: 10) {
            quickActionTile(title: "Send Prompt", symbol: "ellipsis.message", badgeCount: 0) {
                environment.presentedOverlayRoute = .sendPrompt
            }
            quickActionTile(title: "Approvals", symbol: "checkmark.circle", badgeCount: pendingCount) {
                environment.presentedOverlayRoute = .approvals
            }
            quickActionTile(title: "Activity", symbol: "chart.bar.fill", badgeCount: 0) {
                environment.presentedOverlayRoute = .activity
            }
            quickActionTile(title: "Files", symbol: "folder", badgeCount: 0) {
                environment.presentedOverlayRoute = .files
            }
        }
    }

    private func quickActionTile(title: String, symbol: String, badgeCount: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 30, height: 28)

                    if badgeCount > 0 {
                        Text("\(badgeCount)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(AppTheme.vermilionRed, in: Capsule())
                            .offset(x: 9, y: -5)
                    }
                }
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
            .background(
                LinearGradient(
                    colors: [
                        AppTheme.cardBackground,
                        colorScheme == .dark ? AppTheme.nightIndigoCard : AppTheme.softBlush.opacity(0.45)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        badgeCount > 0 ? AppTheme.mutedGold.opacity(0.75) : AppTheme.hairlineBorder,
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(0.03), radius: 8, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 6. Live Preview Card (Shown Strictly When Verified Preview URL Exists)

    private var verifiedPreviewBannerData: (url: URL, label: String, taskID: UUID?)? {
        for task in tasks {
            if let url = task.preview?.url, PreviewURLValidator.isValidCloudPreviewURL(url) {
                return (url, "#\(task.displayNumber) · \(task.repositoryName)", task.id)
            }
        }
        if let ws = selectedWorkspace, let url = ws.verifiedPreviewURL {
            return (url, ws.displayName, nil)
        }
        return nil
    }

    private func livePreviewChipCard(url: URL, title: String, taskID: UUID?) -> some View {
        SectionCard(padding: 13, goldBorder: true) {
            HStack(spacing: 10) {
                Image(systemName: "safari.fill")
                    .font(.title3)
                    .foregroundStyle(AppTheme.fujiBlue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Live Preview Ready · \(title)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text(url.absoluteString)
                        .font(AppTheme.monoFont(size: 11))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Open") {
                    if let taskID {
                        previewTaskID = taskID
                    } else {
                        openURL(url)
                    }
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.softWhite)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppTheme.deepIndigo, in: Capsule())
            }
        }
    }

    // MARK: - 7. Recent Activity Card (1:1 Timeline with Real Backend Events)

    private struct HomeActivityRow: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let timestamp: Date
        let symbol: String
        let tint: Color
        let taskID: UUID?
    }

    private var recentActivityItems: [HomeActivityRow] {
        var rows: [HomeActivityRow] = []

        for req in environment.remoteControlStore.pendingPermissions.prefix(3) {
            rows.append(HomeActivityRow(
                id: "perm-\(req.id.uuidString)",
                title: "Approval required",
                subtitle: "\(req.projectName ?? "Workspace") · \(req.actionTitle)",
                timestamp: req.createdAt,
                symbol: "clock.fill",
                tint: AppTheme.mutedGold,
                taskID: req.taskID
            ))
        }

        for task in tasks.prefix(6) {
            let title: String
            let symbol: String
            let tint: Color
            switch task.status {
            case .completed, .approved, .prCreated:
                title = "Task completed cleanly"
                symbol = "checkmark.circle.fill"
                tint = AppTheme.success
            case .waitingPermission, .reviewRequired:
                title = "Approval required"
                symbol = "clock.fill"
                tint = AppTheme.mutedGold
            case .failed, .cancelled:
                title = "Task \(task.status.displayTitle.lowercased())"
                symbol = "exclamationmark.triangle.fill"
                tint = AppTheme.vermilionRed
            default:
                title = task.status.displayTitle
                symbol = "bolt.circle.fill"
                tint = AppTheme.purple
            }
            rows.append(HomeActivityRow(
                id: "task-\(task.id.uuidString)",
                title: title,
                subtitle: "#\(task.displayNumber) · \(task.repositoryName) — \(task.title)",
                timestamp: task.updatedAt,
                symbol: symbol,
                tint: tint,
                taskID: task.id
            ))
        }

        for ws in workspaces {
            if let evt = ws.recentFileEvents?.first {
                rows.append(HomeActivityRow(
                    id: "file-\(ws.id.uuidString)-\(evt.id)",
                    title: "Workspace updated",
                    subtitle: "\(ws.displayName) · \(evt.filePath)",
                    timestamp: evt.parsedDate ?? ws.lastActiveAt,
                    symbol: "doc.text.fill",
                    tint: AppTheme.fujiBlue,
                    taskID: nil
                ))
            }
        }

        return Array(rows.sorted { $0.timestamp > $1.timestamp }.prefix(4))
    }

    private var recentActivityCard: some View {
        let items = recentActivityItems

        return SectionCard(padding: 15) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    HStack(spacing: 7) {
                        Image(systemName: "waveform")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("Recent Activity")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                    Spacer()
                    Button {
                        environment.presentedOverlayRoute = .activity
                    } label: {
                        HStack(spacing: 3) {
                            Text("See All")
                            Image(systemName: "arrow.right")
                                .font(.caption2.weight(.bold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                    }
                    .buttonStyle(.plain)
                }

                if items.isEmpty {
                    HStack(spacing: 12) {
                        Image("AppMascotLogo")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(AppTheme.mutedGold.opacity(0.6), lineWidth: 1)
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("No recent activity yet")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("Antigravity tasks, approvals, and workspace file updates will appear here.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                    .padding(.vertical, 4)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            Button {
                                if let taskID = item.taskID {
                                    detailTaskID = taskID
                                } else {
                                    environment.presentedOverlayRoute = .activity
                                }
                            } label: {
                                HStack(alignment: .top, spacing: 11) {
                                    VStack(spacing: 3) {
                                        Circle()
                                            .fill(AppTheme.sakuraPink.opacity(0.7))
                                            .frame(width: 6, height: 6)
                                            .padding(.top, 9)
                                        if index < items.count - 1 {
                                            Rectangle()
                                                .fill(AppTheme.sakuraPink.opacity(0.32))
                                                .frame(width: 1.5, height: 30)
                                        }
                                    }

                                    Image(systemName: item.symbol)
                                        .font(.system(size: 18))
                                        .foregroundStyle(item.tint)
                                        .frame(width: 24, height: 24)
                                        .padding(.top, 1)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(AppTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(item.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.textSecondary)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 6)

                                    Text(formatRelativeTime(item.timestamp))
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textMuted)
                                        .padding(.top, 2)
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Sheets

    private var hostStatusDetailSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SectionCard(padding: 14, goldBorder: primaryWorker?.isRecentlyReachable == true) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Windows Execution Host")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        if let worker = primaryWorker {
                            Text("\(worker.name) (\(worker.workerKind)) · Status: \(worker.status.uppercased())")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                            Text("Node \(worker.capabilities?.nodeVersion ?? "Unavailable") · Uptime \(worker.capabilities?.formattedUptime ?? "Unavailable") · CLI agy \(worker.capabilities?.agyCliVersion ?? "Unavailable")")
                                .font(AppTheme.monoFont(size: 11))
                                .foregroundStyle(AppTheme.textMuted)
                            Text("Last heartbeat: \(worker.lastHeartbeatAt.formatted(date: .omitted, time: .standard))")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textSecondary)
                        } else {
                            Text("No Windows host registered yet. Run windows-host.mjs on your machine.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }

                SectionCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Google Antigravity Account")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(activeAntigravity?.accountIdentity ?? "No account linked in this profile")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        if let acct = activeAntigravity {
                            Button("Validate Antigravity Session") {
                                Task {
                                    _ = try? await environment.workspaceStore.validateAntigravity(accountID: acct.id)
                                    await environment.reloadActiveWorkspaceData()
                                }
                            }
                            .font(.caption.weight(.bold))
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.deepIndigo)
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(AppTheme.canvasBackground.ignoresSafeArea())
        .navigationTitle("Controller & Host")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { isShowingHostDetails = false }
            }
        }
    }

    private var workspaceControlPickerSheet: some View {
        List {
            ForEach(workspaces) { ws in
                Button {
                    isShowingWorkspacePickerForControlRoom = false
                    controlRoomTargetID = ws.id
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ws.displayName)
                                .font(.subheadline.weight(.bold))
                            Text(ws.workspacePath)
                                .font(AppTheme.monoFont(size: 11))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        Spacer()
                        Text(ws.liveStatusLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(ws.isEffectivelyLiveOpen ? AppTheme.success : AppTheme.textMuted)
                    }
                }
            }
        }
        .navigationTitle("Select Control Room")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { isShowingWorkspacePickerForControlRoom = false }
            }
        }
    }

    private func formatRelativeTime(_ date: Date) -> String {
        let secs = max(0, Int(Date().timeIntervalSince(date)))
        if secs < 60 { return "now" }
        let mins = secs / 60
        if mins < 60 { return "\(mins)m ago" }
        let hrs = mins / 60
        if hrs < 24 { return "\(hrs)h ago" }
        return "\(hrs / 24)d ago"
    }

    private func statusBanner(_ text: String, isError: Bool) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(isError ? AppTheme.vermilionRed : AppTheme.success)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isError ? AppTheme.dangerSoft : AppTheme.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct IdentifiableUUID: Identifiable {
    let id: UUID
}
