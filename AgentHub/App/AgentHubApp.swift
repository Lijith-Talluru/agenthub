import SwiftUI

@main
struct AgentHubApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var environment = AppEnvironment()
    @State private var isShowingSplash = true

    var body: some Scene {
        WindowGroup {
            ZStack {
                Group {
                    if !environment.isLiveSupabaseActive {
                        AuthOnboardingView(environment: environment)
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
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active, environment.isLiveSupabaseActive {
                    Task {
                        await environment.reloadActiveWorkspaceData()
                    }
                }
            }
            .task(id: environment.isLiveSupabaseActive) {
                guard environment.isLiveSupabaseActive else { return }
                await environment.workspaceStore.loadProfiles()
                await environment.reloadActiveWorkspaceData()
                await environment.connectRealtime()

                while !Task.isCancelled && environment.isLiveSupabaseActive {
                    try? await Task.sleep(for: .seconds(12))
                    if Task.isCancelled || !environment.isLiveSupabaseActive { break }
                    if scenePhase == .active {
                        await environment.reloadActiveWorkspaceData()
                    }
                }
            }
        }
    }
}
