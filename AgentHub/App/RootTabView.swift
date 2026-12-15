import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct RootTabView: View {
    @Bindable var environment: AppEnvironment
    var showDockFlower: Bool = true
    var dockOpacity: Double = 1.0
    var landingBurstTrigger: Int = 0
    @State private var isShowingQuickPrompt = false
    @State private var isKeyboardVisible = false

    var body: some View {
        Group {
            switch environment.selectedTab {
            case .home:
                NavigationStack {
                    HomeRemoteView(environment: environment)
                }
            case .projects:
                NavigationStack {
                    LiveProjectsView(environment: environment)
                }
            case .voice:
                NavigationStack {
                    VoiceCommandView(environment: environment)
                }
            case .settings:
                NavigationStack {
                    SettingsView(viewModel: SettingsViewModel(environment: environment))
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isKeyboardVisible && !environment.isBottomDockHidden {
                SakuraCurvedDockBar(
                    selectedTab: $environment.selectedTab,
                    pendingApprovalsCount: environment.remoteControlStore.pendingPermissionsCount,
                    isRecordingVoice: false,
                    showCenterFlower: showDockFlower,
                    landingBurstTrigger: landingBurstTrigger,
                    onCenterCommandTap: {
                        isShowingQuickPrompt = true
                    }
                )
                .opacity(dockOpacity)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        #if canImport(UIKit)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) {
                isKeyboardVisible = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) {
                isKeyboardVisible = false
            }
        }
        #endif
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
