import SwiftUI

struct RootTabView: View {
    @Bindable var environment: AppEnvironment

    var body: some View {
        TabView(selection: $environment.selectedTab) {
            NavigationStack {
                HomeRemoteView(environment: environment)
            }
            .tabItem {
                Label("Home", systemImage: "house.fill")
            }
            .tag(RootTab.home)

            NavigationStack {
                LiveProjectsView(environment: environment)
            }
            .tabItem {
                Label("Projects", systemImage: "folder.fill")
            }
            .tag(RootTab.projects)

            NavigationStack {
                TasksControlView(environment: environment)
            }
            .tabItem {
                Label("Tasks", systemImage: "checklist")
            }
            .tag(RootTab.tasks)

            NavigationStack {
                PermissionsQueueView(environment: environment)
            }
            .tabItem {
                Label("Approvals", systemImage: "checkmark.shield.fill")
            }
            .badge(environment.remoteControlStore.pendingPermissionsCount)
            .tag(RootTab.approvals)

            NavigationStack {
                UsageControlView(environment: environment)
            }
            .tabItem {
                Label("Usage", systemImage: "gauge.with.dots.needle.33percent")
            }
            .tag(RootTab.usage)
        }
        .tint(environment.selectedTab == .home ? AppTheme.homeTabCoral : AppTheme.inkButton)
    }
}
