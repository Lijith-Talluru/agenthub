import SwiftUI
#if canImport(UIKit)
import UIKit

@MainActor
final class SparkFlowAppDelegate: NSObject, UIApplicationDelegate {
    weak var environment: AppEnvironment?

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        guard let env = environment else { return }
        Task { @MainActor in
            await env.notificationManager.registerAPNsToken(deviceToken, client: env.supabaseClient)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        environment?.notificationManager.recordAPNsRegistrationError(error)
    }
}
#endif

@main
struct AgentHubApp: App {
    #if canImport(UIKit)
    @UIApplicationDelegateAdaptor(SparkFlowAppDelegate.self) private var appDelegate
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("sparkflow.appearance.mode.v2") private var appearanceModeRaw: String = SparkAppearanceMode.indigoDark.rawValue
    @State private var environment = AppEnvironment()
    @State private var isShowingSplash = true

    private var appearanceMode: SparkAppearanceMode {
        SparkAppearanceMode(rawValue: appearanceModeRaw) ?? .indigoDark
    }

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
                .preferredColorScheme(appearanceMode.preferredColorScheme)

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
            .onAppear {
                #if canImport(UIKit)
                appDelegate.environment = environment
                #endif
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
                #if canImport(UIKit)
                appDelegate.environment = environment
                #endif
                guard environment.isLiveSupabaseActive else { return }
                await environment.notificationManager.requestAuthorizationAndRegisterForRemoteNotifications()
                await environment.notificationManager.syncCachedAPNsTokenIfNeeded(client: environment.supabaseClient)
                await environment.notificationStore.refreshPermissionStatus()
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
