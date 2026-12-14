import SwiftUI

struct RootTabView: View {
    @Bindable var environment: AppEnvironment

    var body: some View {
        TabView(selection: $environment.selectedTab) {
            NavigationStack {
                DashboardView(environment: environment)
            }
            .tabItem {
                Label("Home", systemImage: "house.fill")
            }
            .tag(RootTab.dashboard)

            NavigationStack {
                TaskHistoryView(environment: environment)
            }
            .tabItem {
                Label("Tasks", systemImage: "checklist")
            }
            .tag(RootTab.history)

            NavigationStack {
                AgentsView(
                    viewModel: AgentsViewModel(
                        registry: environment.providerRegistry,
                        taskService: environment.taskService
                    )
                )
            }
            .tabItem {
                Label("Agents", systemImage: "cpu")
            }
            .tag(RootTab.agents)

            NavigationStack {
                ProjectsView(environment: environment)
            }
            .tabItem {
                Label("Projects", systemImage: "folder")
            }
            .tag(RootTab.projects)

            NavigationStack {
                SettingsView(viewModel: SettingsViewModel(environment: environment))
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
            .tag(RootTab.settings)
        }
        .tint(environment.selectedTab == .dashboard ? AppTheme.homeTabCoral : AppTheme.inkButton)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SakuraWorkspaceFooter(
                workspaceName: environment.workspaceStore.activeProfile?.name,
                antigravityIdentity: environment.workspaceStore.activeAntigravityAccount?.label,
                githubLogin: environment.workspaceStore.activeGitHubConnection?.githubAccountLogin
            ) {
                environment.isPresentingProfileSwitcher = true
            }
        }
        .sheet(isPresented: $environment.isPresentingNewTaskModal) {
            NavigationStack {
                NewTaskView(environment: environment)
            }
        }
        .sheet(isPresented: $environment.isPresentingProfileSwitcher) {
            ProfileSelectionView(environment: environment, allowDismiss: true)
        }
    }
}
