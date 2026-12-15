import SwiftUI

struct RootTabView: View {
    @Bindable var environment: AppEnvironment
    var sakuraNamespace: Namespace.ID
    var showDockFlower: Bool = true
    var dockOpacity: Double = 1.0
    var landingBurstTrigger: Int = 0
    @State private var isShowingQuickPrompt = false

    var body: some View {
        ZStack {
            NavigationStack {
                HomeRemoteView(environment: environment)
            }
            .opacity(environment.selectedTab == .home ? 1 : 0)
            .allowsHitTesting(environment.selectedTab == .home)
            .accessibilityHidden(environment.selectedTab != .home)

            NavigationStack {
                LiveProjectsView(environment: environment)
            }
            .opacity(environment.selectedTab == .projects ? 1 : 0)
            .allowsHitTesting(environment.selectedTab == .projects)
            .accessibilityHidden(environment.selectedTab != .projects)

            NavigationStack {
                VoiceCommandView(environment: environment)
            }
            .opacity(environment.selectedTab == .voice ? 1 : 0)
            .allowsHitTesting(environment.selectedTab == .voice)
            .accessibilityHidden(environment.selectedTab != .voice)

            NavigationStack {
                SettingsView(viewModel: SettingsViewModel(environment: environment))
            }
            .opacity(environment.selectedTab == .settings ? 1 : 0)
            .allowsHitTesting(environment.selectedTab == .settings)
            .accessibilityHidden(environment.selectedTab != .settings)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SakuraCurvedDockBar(
                selectedTab: $environment.selectedTab,
                pendingApprovalsCount: environment.remoteControlStore.pendingPermissionsCount,
                isRecordingVoice: false,
                sakuraNamespace: sakuraNamespace,
                sharedFlowerID: "sparkflow.shared.sakura",
                showCenterFlower: showDockFlower,
                landingBurstTrigger: landingBurstTrigger,
                onCenterCommandTap: {
                    isShowingQuickPrompt = true
                }
            )
            .opacity(dockOpacity)
        }
        .sheet(isPresented: $isShowingQuickPrompt) {
            NavigationStack {
                PromptsControlView(environment: environment)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { isShowingQuickPrompt = false }
                        }
                    }
            }
        }
        .sheet(item: $environment.presentedOverlayRoute) { route in
            NavigationStack {
                overlayDestination(for: route)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { environment.presentedOverlayRoute = nil }
                        }
                    }
            }
        }
        .sheet(isPresented: $environment.isPresentingNewTaskModal) {
            NavigationStack {
                NewTaskView(environment: environment)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { environment.isPresentingNewTaskModal = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $environment.isPresentingProfileSwitcher) {
            ProfileSelectionView(environment: environment, allowDismiss: true)
        }
    }

    @ViewBuilder
    private func overlayDestination(for route: RemoteOverlayRoute) -> some View {
        switch route {
        case .sendPrompt:
            PromptsControlView(environment: environment)
        case .approvals:
            PermissionsQueueView(environment: environment)
        case .activity:
            ActivityLogsHubView(environment: environment)
        case .files:
            ProjectFilesHubView(environment: environment)
        case .usage:
            UsageControlView(environment: environment)
        }
    }
}
