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

    private var showcasedWorkspaces: [CloudWorkspaceRecord] {
        liveWorkspaces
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
        SakuraScreenScaffold(topHeight: 420, topOpacity: 0.98, bottomHeight: 140) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    homeHeader
                    greetingAndStatusBlock

                    SakuraHeroHorizonWave()
                        .padding(.top, 2)

                    if let feedbackMessage {
                        statusBanner(feedbackMessage, isError: false)
                    }
                    if let errorMessage {
                        statusBanner(errorMessage, isError: true)
                    }

                    liveProjectsSection
                    controlRoomFeatureCard
                    quickActionsStrip

                    if let previewBanner = verifiedPreviewBannerData {
                        livePreviewChipCard(url: previewBanner.url, title: previewBanner.label, taskID: previewBanner.taskID)
                    }

                    recentActivityCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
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

    // MARK: - 1. Cinematic Header (Enso + SparkFlow + スパークフロー + Bell)

    private var homeHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            SakuraEnsoEmblem(size: 54)
                .accessibilityLabel("SparkFlow Sakura emblem")

            VStack(alignment: .leading, spacing: 1) {
                Text("SparkFlow")
                    .font(AppTheme.editorialFont(size: 29, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .shadow(color: colorScheme == .dark ? Color.black.opacity(0.45) : .clear, radius: 4, x: 0, y: 1)
                    .lineLimit(1)

                Text("スパークフロー")
                    .font(.system(size: 11.5, weight: .medium))
                    .tracking(1.6)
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
                            .background(
                                colorScheme == .dark ? AppTheme.deepIndigo.opacity(0.86) : AppTheme.cardBackground,
                                in: Circle()
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(AppTheme.mutedGold.opacity(0.42), lineWidth: 1)
                            )
                            .shadow(color: Color.black.opacity(0.25), radius: 8, x: 0, y: 3)

                        if environment.notificationStore.unreadCount > 0 || environment.remoteControlStore.pendingPermissionsCount > 0 {
                            Circle()
                                .fill(AppTheme.vermilionRed)
                                .frame(width: 9, height: 9)
                                .overlay(Circle().stroke(AppTheme.softWhite, lineWidth: 1.2))
                                .offset(x: -1, y: 1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notifications")
            }
        }
        .padding(.top, 2)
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
                        .strokeBorder(AppTheme.mutedGold.opacity(0.75), lineWidth: 1.2)
                )
                .shadow(color: Color.black.opacity(0.22), radius: 6, x: 0, y: 2)
        }
        .accessibilityLabel("Workspace and Spark mascot menu")
    }

    // MARK: - 2. Hero Greeting & Antigravity Status

    private var greetingAndStatusBlock: some View {
        let worker = primaryWorker
        let ageSeconds = worker.map { max(0, Int(Date().timeIntervalSince($0.lastHeartbeatAt))) } ?? 0
        let workerOnline = worker.map { ($0.status == "online" || $0.status == "busy") && ageSeconds < 120 } ?? false
        let agConnected = activeAntigravity?.authStatus == .connected
        let ideOpen = (worker?.capabilities?.ideRunning ?? false) || !liveWorkspaces.isEmpty
        let hasActiveRemoteTask = tasks.contains { $0.status.isActiveExecution }

        let dotColor: Color = {
            if !workerOnline { return AppTheme.vermilionRed }
            if ideOpen || hasActiveRemoteTask { return Color(red: 0.22, green: 0.84, blue: 0.48) }
            if agConnected { return AppTheme.fujiBlue }
            return AppTheme.mutedGold
        }()

        let statusText: String = {
            if !workerOnline {
                return worker != nil ? "Windows host offline" : "Waiting for Windows host connection"
            }
            if !agConnected, let worker {
                return "Host \(worker.name) online · Link Antigravity"
            }
            if hasActiveRemoteTask {
                return "Antigravity running remote task ✨"
            }
            if ideOpen {
                let n = max(liveWorkspaces.count, 1)
                return n == 1 ? "Antigravity is active · 1 open window" : "Antigravity is active · \(n) open windows"
            }
            return "Antigravity app closed · Host standby"
        }()

        return VStack(alignment: .leading, spacing: 2) {
            Text(timeOfDayGreeting)
                .font(AppTheme.editorialFont(size: 19, weight: .medium))
                .foregroundStyle(AppTheme.champagneGold)
                .shadow(color: colorScheme == .dark ? Color.black.opacity(0.45) : .clear, radius: 4, x: 0, y: 1)

            HStack(spacing: 8) {
                Text(developerDisplayName)
                    .font(AppTheme.editorialFont(size: 35, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .shadow(color: colorScheme == .dark ? Color.black.opacity(0.50) : .clear, radius: 6, x: 0, y: 2)
                    .lineLimit(1)
                SakuraBlossomMark(size: 26)
                    .shadow(color: AppTheme.sakuraPink.opacity(0.45), radius: 6, x: 0, y: 0)
            }

            Button {
                isShowingHostDetails = true
            } label: {
                HStack(spacing: 7) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: dotColor.opacity(0.6), radius: 4, x: 0, y: 0)
                    Text(statusText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.textPrimary.opacity(0.92))
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 3)
        }
        .padding(.top, 10)
    }

    // MARK: - 3. Live Projects Section (1:1 Stacked Scenic Dark Glass Cards)

    private var liveProjectsSection: some View {
        let displayCards = showcasedWorkspaces

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                HStack(spacing: 7) {
                    SakuraBlossomMark(size: 16)
                    Text("Live Projects")
                        .font(AppTheme.editorialFont(size: 18.5, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                }
                Spacer()
                Button {
                    environment.selectedTab = .projects
                } label: {
                    HStack(spacing: 4) {
                        Text("View All")
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.champagneGold)
                }
                .buttonStyle(.plain)
            }

            if displayCards.isEmpty {
                SectionCard(padding: 15, goldBorder: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("No Antigravity workspaces discovered yet.")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("Open a folder in Antigravity IDE on Windows or create a new project to control sessions remotely.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        HStack(spacing: 10) {
                            Button("Create Project") {
                                isShowingCreateProject = true
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.deepIndigo)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AppTheme.champagneGold, in: Capsule())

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
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(Array(displayCards.prefix(3).enumerated()), id: \.element.id) { index, ws in
                        liveProjectScenicCard(ws, useGitHubMark: index > 0 && ws.repositoryID != nil)
                    }
                }
            }
        }
    }

    private func liveProjectScenicCard(_ ws: CloudWorkspaceRecord, useGitHubMark: Bool) -> some View {
        let pendingCount = environment.remoteControlStore.pendingPermissions(for: ws, tasks: tasks).count
        let latestTask = tasks.first {
            $0.localWorkspaceID == ws.id
            || ($0.windowID == ws.shortWindowID && !ws.shortWindowID.isEmpty)
            || ($0.localWorkspacePath?.caseInsensitiveCompare(ws.workspacePath) == .orderedSame)
        }
        let hasApproval = pendingCount > 0 || latestTask?.status == .waitingPermission || latestTask?.status == .reviewRequired
        let isLive = ws.isEffectivelyLiveOpen

        let pillTitle: String = {
            if hasApproval { return "Awaiting Approval" }
            if isLive { return "Running" }
            return "Disconnected"
        }()

        let pillIcon: String = {
            if hasApproval { return "dollarsign.circle.fill" }
            if isLive { return "play.fill" }
            return "pause.circle.fill"
        }()

        let pillColor: Color = {
            if hasApproval { return AppTheme.mutedGold }
            if isLive { return AppTheme.sakuraSuccess }
            return AppTheme.textMuted
        }()

        let sessionSubtitle: String = {
            if let tab = ws.sessionIdentifiers.first {
                return "Workspace · \(tab)"
            }
            if let task = latestTask {
                return "Workspace · Session #\(task.displayNumber)"
            }
            return "Workspace · \(ws.shortWindowID) · \(ws.currentBranch)"
        }()

        let activitySnippet: String = {
            if let tab = ws.activeEditorFile, !tab.isEmpty {
                return tab
            }
            if let task = latestTask {
                return task.title
            }
            if let recent = ws.recentFileEvents?.first {
                return recent.filePath
            }
            return isLive ? "Antigravity IDE active" : "Tap to resume session"
        }()

        let cardInkBase = colorScheme == .dark
            ? Color(red: 0.145, green: 0.157, blue: 0.251).opacity(0.92)
            : AppTheme.deepIndigo.opacity(0.92)

        return Button {
            selectedWorkspaceID = ws.id
            environment.selectedWorkspaceID = ws.id
            controlRoomTargetID = ws.id
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(cardInkBase)

                Image("ProjectCardSceneryBg")
                    .resizable()
                    .scaledToFill()
                    .frame(height: 92)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .opacity(0.76)
                    .mask(
                        LinearGradient(
                            colors: [.white.opacity(0.18), .white.opacity(0.65), .white],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                cardInkBase.opacity(0.92),
                                cardInkBase.opacity(0.62),
                                Color.clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                HStack(spacing: 12) {
                    ZStack(alignment: .topTrailing) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color(red: 0.10, green: 0.11, blue: 0.18))
                                .frame(width: 50, height: 50)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(AppTheme.softWhite.opacity(0.16), lineWidth: 1)
                                )

                            if useGitHubMark || (!isLive && ws.repositoryID != nil) {
                                GitHubMarkBadge(size: 32)
                            } else {
                                AntigravityBrandMark(size: 32)
                            }
                        }

                        Circle()
                            .fill(hasApproval ? AppTheme.mutedGold : (isLive ? Color(red: 0.22, green: 0.85, blue: 0.48) : AppTheme.textMuted))
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(Color(red: 0.10, green: 0.11, blue: 0.18), lineWidth: 1.5))
                            .offset(x: 2, y: -2)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(ws.displayName)
                            .font(.system(size: 16.5, weight: .bold))
                            .foregroundStyle(AppTheme.softWhite)
                            .lineLimit(1)

                        Text(sessionSubtitle)
                            .font(.caption)
                            .foregroundStyle(AppTheme.softWhite.opacity(0.76))
                            .lineLimit(1)

                        HStack(spacing: 7) {
                            HStack(spacing: 4) {
                                Image(systemName: pillIcon)
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(pillTitle)
                                    .font(.caption2.weight(.bold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .foregroundStyle(hasApproval ? AppTheme.champagneGold : AppTheme.softWhite)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(pillColor.opacity(hasApproval ? 0.30 : 0.72), in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(pillColor.opacity(0.65), lineWidth: 0.7)
                            )

                            Text("|")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.softWhite.opacity(0.45))

                            Text(activitySnippet)
                                .font(.caption)
                                .foregroundStyle(AppTheme.softWhite.opacity(0.84))
                                .lineLimit(1)
                        }
                        .padding(.top, 1)
                    }

                    Spacer(minLength: 4)

                    ZStack {
                        Circle()
                            .fill(AppTheme.sakuraPink)
                            .frame(width: 28, height: 28)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(AppTheme.deepIndigo)
                    }
                    .shadow(color: AppTheme.sakuraPink.opacity(0.35), radius: 5, x: 0, y: 1)
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 12)
            }
            .frame(minHeight: 92)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                (hasApproval ? AppTheme.mutedGold : AppTheme.sakuraPink).opacity(0.55),
                                AppTheme.softWhite.opacity(0.18),
                                AppTheme.mutedGold.opacity(0.35)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 4. Control Room Feature Card (1:1 Gold Halo Sakura + Night Pagoda + Enter Pill)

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
                    .frame(height: 122)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .opacity(0.88)

                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.deepIndigo.opacity(0.82), AppTheme.deepIndigo.opacity(0.30), Color.clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                HStack(spacing: 14) {
                    ControlRoomSakuraHalo(size: 74)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Control Room")
                            .font(AppTheme.editorialFont(size: 22, weight: .bold))
                            .foregroundStyle(AppTheme.softWhite)

                        Text("Manage your Antigravity sessions with ease.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.softWhite.opacity(0.86))
                            .lineLimit(2)

                        if let ws = selectedWorkspace {
                            Text("\(ws.displayName) · \(ws.shortWindowID)")
                                .font(AppTheme.monoFont(size: 10.5))
                                .foregroundStyle(AppTheme.champagneGold)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 4) {
                        Text("Enter")
                        Image(systemName: "arrow.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.deepIndigo)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        LinearGradient(
                            colors: [AppTheme.champagneGold, Color(red: 0.87, green: 0.74, blue: 0.50)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Capsule()
                    )
                    .shadow(color: AppTheme.mutedGold.opacity(0.42), radius: 8, x: 0, y: 2)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 14)
            }
            .frame(minHeight: 122)
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [AppTheme.champagneGold.opacity(0.75), AppTheme.sakuraPink.opacity(0.45), AppTheme.mutedGold.opacity(0.65)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.15
                    )
            )
            .shadow(color: Color.black.opacity(0.32), radius: 14, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Enter Antigravity Control Room")
    }

    // MARK: - 5. Quick Actions Strip (4 Dark Glass Tiles + Gold Line Icons)

    private var quickActionsStrip: some View {
        let pendingCount = environment.remoteControlStore.pendingPermissionsCount

        return HStack(spacing: 10) {
            quickActionTile(title: "Send Prompt", symbol: "ellipsis.message", badgeCount: 0) {
                environment.presentedOverlayRoute = .sendPrompt
            }
            quickActionTile(title: "Approvals", symbol: "checkmark.shield", badgeCount: pendingCount) {
                environment.presentedOverlayRoute = .approvals
            }
            quickActionTile(title: "Activity", symbol: "chart.bar", badgeCount: 0) {
                environment.presentedOverlayRoute = .activity
            }
            quickActionTile(title: "Files", symbol: "folder", badgeCount: 0) {
                environment.presentedOverlayRoute = .files
            }
        }
    }

    private func quickActionTile(title: String, symbol: String, badgeCount: Int, action: @escaping () -> Void) -> some View {
        let tileBG = colorScheme == .dark
            ? LinearGradient(
                colors: [Color(red: 0.17, green: 0.18, blue: 0.28).opacity(0.92), Color(red: 0.12, green: 0.13, blue: 0.21).opacity(0.95)],
                startPoint: .top,
                endPoint: .bottom
            )
            : LinearGradient(
                colors: [AppTheme.cardBackground, AppTheme.softBlush.opacity(0.45)],
                startPoint: .top,
                endPoint: .bottom
            )

        return Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(colorScheme == .dark ? AppTheme.champagneGold : AppTheme.deepIndigo)
                        .frame(width: 30, height: 28)

                    if badgeCount > 0 {
                        Text("\(badgeCount)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5.5)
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
            .background(tileBG, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        badgeCount > 0
                            ? AppTheme.mutedGold.opacity(0.75)
                            : (colorScheme == .dark ? AppTheme.mutedGold.opacity(0.28) : AppTheme.hairlineBorder),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.04), radius: 8, x: 0, y: 3)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 6. Live Preview Card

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
                .foregroundStyle(AppTheme.deepIndigo)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppTheme.champagneGold, in: Capsule())
            }
        }
    }

    // MARK: - 7. Recent Activity Panel (Dark Glass + Sakura Branch Silhouette + Timeline)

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
        var seenKeys = Set<String>()
        var approvalTaskIDs = Set<UUID>()

        for req in environment.remoteControlStore.pendingPermissions.prefix(3) {
            approvalTaskIDs.insert(req.taskID)
            let subtitle = "\(req.projectName ?? "Workspace") · \(req.actionTitle)"
            guard seenKeys.insert("perm:\(subtitle.lowercased())").inserted else { continue }
            rows.append(HomeActivityRow(
                id: "perm-\(req.id.uuidString)",
                title: "Approval required",
                subtitle: subtitle,
                timestamp: req.createdAt,
                symbol: "clock.fill",
                tint: AppTheme.mutedGold,
                taskID: req.taskID
            ))
        }

        for task in tasks.prefix(6) {
            if task.status == .waitingPermission && approvalTaskIDs.contains(task.id) {
                continue
            }
            let title: String
            let symbol: String
            let tint: Color
            switch task.status {
            case .completed, .approved, .prCreated:
                title = "Task completed successfully"
                symbol = "checkmark.circle.fill"
                tint = AppTheme.sakuraSuccess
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
                tint = Color(red: 0.56, green: 0.36, blue: 0.96)
            }
            let subtitle = "#\(task.displayNumber) · \(task.repositoryName) — \(task.title)"
            guard seenKeys.insert("task:\(task.id.uuidString)").inserted else { continue }
            rows.append(HomeActivityRow(
                id: "task-\(task.id.uuidString)",
                title: title,
                subtitle: subtitle,
                timestamp: task.updatedAt,
                symbol: symbol,
                tint: tint,
                taskID: task.id
            ))
        }

        for ws in workspaces {
            if let evt = ws.recentFileEvents?.first {
                let subtitle = "\(ws.displayName) · \(evt.filePath)"
                guard seenKeys.insert("file:\(subtitle.lowercased())").inserted else { continue }
                rows.append(HomeActivityRow(
                    id: "file-\(ws.id.uuidString)-\(evt.id)",
                    title: "Workspace updated",
                    subtitle: subtitle,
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
        let panelBase = colorScheme == .dark
            ? Color(red: 0.133, green: 0.145, blue: 0.231).opacity(0.92)
            : AppTheme.cardBackground

        return ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(panelBase)

            if colorScheme == .dark {
                Image("ActivityCardSakuraBg")
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(0.62)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .allowsHitTesting(false)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("Recent Activity")
                            .font(AppTheme.editorialFont(size: 18, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                    Spacer()
                    Button {
                        environment.presentedOverlayRoute = .activity
                    } label: {
                        HStack(spacing: 4) {
                            Text("See All")
                            Image(systemName: "arrow.right")
                                .font(.caption2.weight(.bold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.champagneGold)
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
                                    .strokeBorder(AppTheme.mutedGold.opacity(0.65), lineWidth: 1)
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("No recent activity yet")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("Antigravity tasks, approvals, and workspace updates will stream here.")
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
                                            .fill(AppTheme.sakuraPink.opacity(0.8))
                                            .frame(width: 6, height: 6)
                                            .padding(.top, 9)
                                        if index < items.count - 1 {
                                            Rectangle()
                                                .fill(AppTheme.sakuraPink.opacity(0.34))
                                                .frame(width: 1.5, height: 28)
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
            .padding(16)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.24), radius: 12, x: 0, y: 4)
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
                            .tint(AppTheme.mutedGold)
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
            .foregroundStyle(isError ? AppTheme.vermilionRed : AppTheme.sakuraSuccess)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isError ? AppTheme.dangerSoft : AppTheme.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct IdentifiableUUID: Identifiable {
    let id: UUID
}
