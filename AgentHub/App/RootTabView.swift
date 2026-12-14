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
                PermissionsQueueView(environment: environment)
            }
            .tabItem {
                Label("Permissions", systemImage: "checkmark.shield.fill")
            }
            .badge(environment.remoteControlStore.pendingPermissionsCount)
            .tag(RootTab.permissions)

            NavigationStack {
                PromptsControlView(environment: environment)
            }
            .tabItem {
                Label("Prompts", systemImage: "text.bubble.fill")
            }
            .tag(RootTab.prompts)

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
