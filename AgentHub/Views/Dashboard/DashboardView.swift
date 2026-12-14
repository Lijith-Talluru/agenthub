import SwiftUI

struct DashboardView: View {
    let environment: AppEnvironment
    @State private var viewModel: DashboardViewModel
    @State private var isShowingNewTask = false
    @State private var isShowingNotifications = false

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

            FujiAtmosphereView(placement: .topHeader, height: 220, opacity: 0.65)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    topBar
                    greetingBlock
                    statsRow
                    newTaskCTA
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
        .sheet(isPresented: $isShowingNotifications) {
            notificationsSheet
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
                Button("Coding Agents", systemImage: "cpu") {
                    environment.selectedTab = .agents
                }
                Button("Projects", systemImage: "folder") {
                    environment.selectedTab = .projects
                }
                Button("Settings", systemImage: "gearshape") {
                    environment.selectedTab = .settings
                }
            } label: {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 36, height: 36)
            }

            Spacer()

            Button {
                isShowingNotifications = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bell")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .frame(width: 36, height: 36)
                    if !viewModel.reviewRequiredTasks.isEmpty {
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
            .onTapGesture { environment.selectedTab = .history }

            StatPastelTileView(
                count: viewModel.completedCount,
                label: "Completed",
                systemImage: "checkmark",
                tint: AppTheme.success,
                background: AppTheme.successSoft
            )
            .onTapGesture { environment.selectedTab = .history }

            StatPastelTileView(
                count: viewModel.failedCount,
                label: "Failed",
                systemImage: "xmark",
                tint: AppTheme.danger,
                background: AppTheme.dangerSoft
            )
            .onTapGesture { environment.selectedTab = .history }
        }
    }

    private var newTaskCTA: some View {
        InkPillButton(title: "New Task", trailingEmoji: "✨") {
            isShowingNewTask = true
        }
    }

    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recent Activity")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Button {
                    environment.selectedTab = .history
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

    private var notificationsSheet: some View {
        NavigationStack {
            List {
                if viewModel.reviewRequiredTasks.isEmpty {
                    Text("All previews reviewed.")
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    Section("Review Required") {
                        ForEach(viewModel.reviewRequiredTasks) { task in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(task.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(AgentTask.reviewPromptMessage)
                                    .font(.caption)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .onTapGesture {
                                isShowingNotifications = false
                                environment.openTask(task.id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Activity Alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isShowingNotifications = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
