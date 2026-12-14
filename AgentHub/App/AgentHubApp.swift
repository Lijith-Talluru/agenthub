import SwiftUI

@main
struct AgentHubApp: App {
    @State private var environment = AppEnvironment()
    @State private var isShowingSplash = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                Group {
                    if !environment.isLiveSupabaseActive {
                        AuthOnboardingView(environment: environment)
                    } else if environment.workspaceStore.activeProfile == nil {
                        ProfileSelectionView(environment: environment)
                    } else {
                        RootTabView(environment: environment)
                    }
                }
                .preferredColorScheme(.light)

                if isShowingSplash {
                    SplashView {
                        withAnimation(.easeInOut(duration: 0.35)) {
                            isShowingSplash = false
                        }
                    }
                    .transition(.opacity)
                    .zIndex(1)
                }
            }
            .onOpenURL { url in
                environment.handleDeepLink(url)
            }
            .task {
                if environment.isLiveSupabaseActive {
                    await environment.workspaceStore.loadProfiles()
                    await environment.reloadActiveWorkspaceData()
                    await environment.connectRealtime()
                }
            }
        }
    }
}
