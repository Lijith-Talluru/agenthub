import SwiftUI

struct DashboardView: View {
    enum EcosystemRoute: Hashable {
        case notifications
        case notificationPreferences
        case pendingApprovals
        case liveTasks
        case aiUsage
        case providerManagement
        case budgetSettings
        case widgetGallery
        case agentActivity
        case workspaceAccounts
        case createProject
        case companionStatus
        case agents
        case projects
        case history
        case settings
    }

    let environment: AppEnvironment
    @State private var viewModel: DashboardViewModel
    @State private var isShowingNewTask = false
    @State private var isShowingCreateProject = false
    @State private var activeRoute: EcosystemRoute?

    init(environment: AppEnvironment) {
        self.environment = environment
        _viewModel = State(initialValue: DashboardViewModel(
            taskService: environment.taskService,
            repositoryService: environment.repositoryService
        ))
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.canvasBackground.ignoresSafeArea()

            SakuraTopWatermark(height: 220, opacity: 0.65)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    topBar
                    greetingBlock
                    statsRow
                    newTaskCTA
                    ecosystemQuickStrip
                    recentActivitySection
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .refreshable {
                await viewModel.refresh()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $isShowingNewTask) {
            NewTaskView(environment: environment)
        }
        .navigationDestination(isPresented: $isShowingCreateProject) {
            CreateNewProjectView(environment: environment)
        }
        .navigationDestination(item: $activeRoute) { route in
            destinationView(for: route)
        }
        .onChange(of: environment.activeDeepLink) { _, link in
            guard let link else { return }
            environment.activeDeepLink = nil
            switch link {
            case .notifications: activeRoute = .notifications
            case .notificationPreferences: activeRoute = .notificationPreferences
            case .pendingApprovals: activeRoute = .pendingApprovals
            case .liveTasks: activeRoute = .liveTasks
            case .aiUsage: activeRoute = .aiUsage
            case .providerManagement: activeRoute = .providerManagement
            case .budgetSettings: activeRoute = .budgetSettings
            case .widgetGallery: activeRoute = .widgetGallery
            case .agentActivity: activeRoute = .agentActivity
            default: break
            }
        }
        .task {
            await viewModel.load()
        }
    }

    private var topBar: some View {
        HStack {
            Menu {
                Button("New Coding Task", systemImage: "plus.circle") {
                    isShowingNewTask = true
                }
                Button("Create New Project", systemImage: "folder.badge.plus") {
                    isShowingCreateProject = true
                }
                Button("Desktop Companion & Sync", systemImage: "laptopcomputer.and.arrow.down") {
                    activeRoute = .companionStatus
                }
                Button("Pending Approvals", systemImage: "checkmark.seal") {
                    activeRoute = .pendingApprovals
                }
                Button("Active Live Tasks", systemImage: "bolt.circle") {
                    activeRoute = .liveTasks
                }
                Button("AI Usage & Budget", systemImage: "chart.bar.xaxis") {
                    activeRoute = .aiUsage
                }
                Button("Widgets & Lock Screen", systemImage: "square.grid.2x2") {
                    activeRoute = .widgetGallery
                }
                Button("Notification Center", systemImage: "bell") {
                    activeRoute = .notifications
                }
                Button("Workspace Accounts", systemImage: "person.badge.key") {
                    activeRoute = .workspaceAccounts
                }
                Button("Switch Workspace Profile", systemImage: "person.2.crop.square.stack") {
                    environment.isPresentingProfileSwitcher = true
                }
                Divider()
                Button("Coding Agents", systemImage: "cpu") {
                    activeRoute = .agents
                }
                Button("Projects", systemImage: "folder") {
                    activeRoute = .projects
                }
                Button("Settings", systemImage: "gearshape") {
                    activeRoute = .settings
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 36, height: 36)
            }

            Spacer()

            Button {
                activeRoute = .notifications
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bell")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 36, height: 36)
                    if environment.notificationStore.unreadCount > 0 || !viewModel.reviewRequiredTasks.isEmpty {
                        Circle()
                            .fill(AppTheme.homeTabCoral)
                            .frame(width: 8, height: 8)
                            .offset(x: -5, y: 6)
                    }
                }
            }
        }
    }

    private var greetingBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Hello, Developer! 👋")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
            Text("Let's build something amazing today.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.textSecondary)
        }
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            StatPastelTileView(
                count: viewModel.activeCount,
                label: "Active",
                systemImage: "play.fill",
                tint: AppTheme.accent,
                background: AppTheme.accentSoft
            )
            .onTapGesture { activeRoute = .liveTasks }

            StatPastelTileView(
                count: viewModel.completedCount,
                label: "Completed",
                systemImage: "checkmark",
                tint: AppTheme.success,
                background: AppTheme.successSoft
            )
            .onTapGesture { activeRoute = .history }

            StatPastelTileView(
                count: viewModel.failedCount,
                label: "Failed",
                systemImage: "xmark",
                tint: AppTheme.danger,
                background: AppTheme.dangerSoft
            )
            .onTapGesture { activeRoute = .history }
        }
    }

    private var newTaskCTA: some View {
        VStack(spacing: 10) {
            InkPillButton(title: "New Task", trailingEmoji: "✨") {
                isShowingNewTask = true
            }

            Button {
                isShowingCreateProject = true
            } label: {
                Label("Create New Project on GitHub", systemImage: "folder.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.inkBlack)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.white, in: Capsule())
                    .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var ecosystemQuickStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                quickPill(
                    title: "Approvals (\(viewModel.reviewRequiredTasks.count))",
                    systemImage: "eye.circle.fill",
                    tint: AppTheme.mutedVermilion
                ) { activeRoute = .pendingApprovals }

                quickPill(
                    title: geminiSummaryLabel,
                    systemImage: "sparkles",
                    tint: AppTheme.inkBlack
                ) { activeRoute = .aiUsage }

                quickPill(
                    title: "Live Activities",
                    systemImage: "waveform.path",
                    tint: AppTheme.fujiBlue
                ) { activeRoute = .liveTasks }

                quickPill(
                    title: "Widgets (9)",
                    systemImage: "square.grid.2x2",
                    tint: AppTheme.sakuraPink
                ) { activeRoute = .widgetGallery }
            }
        }
    }

    private var geminiSummaryLabel: String {
        if let pct = environment.aiUsageStore.geminiUsage.verifiedPercentage {
            return "Gemini \(pct)%"
        }
        return "AI Usage"
    }

    private func quickPill(title: String, systemImage: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.inkBlack)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white, in: Capsule())
            .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent Activity")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Button {
                    activeRoute = .agentActivity
                } label: {
                    HStack(spacing: 3) {
                        Text("See all")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textSecondary)
                }
            }

            if viewModel.tasks.isEmpty {
                SakuraEmptyStateView(
                    title: "No tasks yet. Your next development task starts here.",
                    message: "Connect a GitHub repository and submit a prompt to run Antigravity remotely.",
                    actionTitle: "Start New Task"
                ) {
                    isShowingNewTask = true
                }
            } else {
                ForEach(viewModel.tasks.prefix(4)) { task in
                    NavigationLink {
                        TaskDetailView(environment: environment, taskID: task.id)
                    } label: {
                        TaskSummaryRowView(task: task)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func destinationView(for route: EcosystemRoute) -> some View {
        switch route {
        case .notifications:
            NotificationCenterView(environment: environment)
        case .notificationPreferences:
            NotificationPreferencesView(store: environment.notificationStore)
        case .pendingApprovals:
            PendingApprovalsView(environment: environment)
        case .liveTasks:
            ActiveLiveTasksView(environment: environment)
        case .aiUsage:
            AIUsageDashboardView(environment: environment)
        case .providerManagement:
            AIProviderManagementView(store: environment.aiUsageStore)
        case .budgetSettings:
            BudgetSettingsView(store: environment.aiUsageStore)
        case .widgetGallery:
            WidgetSetupGuideView(environment: environment)
        case .agentActivity:
            AgentActivityView(environment: environment)
        case .workspaceAccounts:
            AccountConnectionsView(environment: environment)
        case .createProject:
            CreateNewProjectView(environment: environment)
        case .companionStatus:
            DesktopCompanionStatusView(environment: environment)
        case .agents:
            AgentsView(viewModel: AgentsViewModel(registry: environment.providerRegistry, taskService: environment.taskService))
        case .projects:
            ProjectsView(environment: environment)
        case .history:
            TaskHistoryView(environment: environment)
        case .settings:
            SettingsView(viewModel: SettingsViewModel(environment: environment))
        }
    }
}
