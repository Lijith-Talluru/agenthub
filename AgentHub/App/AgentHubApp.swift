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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("sparkflow.appearance.mode.v2") private var appearanceModeRaw: String = SparkAppearanceMode.indigoDark.rawValue
    @Namespace private var sakuraNamespace

    @State private var environment = AppEnvironment()
    @State private var hasCompletedLaunchAnimation = false
    @State private var launchPhase: SakuraLaunchPhase = .loading
    @State private var isFlowerDocked = false
    @State private var dockOpacity: Double = 0.0
    @State private var landingBurstTrigger: Int = 0
    @State private var launchTask: Task<Void, Never>?

    private let sharedFlowerID = "sparkflow.shared.sakura"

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
                        RootTabView(
                            environment: environment,
                            sakuraNamespace: sakuraNamespace,
                            showDockFlower: isFlowerDocked || hasCompletedLaunchAnimation,
                            dockOpacity: hasCompletedLaunchAnimation ? 1.0 : dockOpacity,
                            landingBurstTrigger: landingBurstTrigger
                        )
                    }
                }
                .preferredColorScheme(appearanceMode.preferredColorScheme)
                .allowsHitTesting(hasCompletedLaunchAnimation || launchPhase == .traveling || launchPhase == .landed)

                if !hasCompletedLaunchAnimation {
                    SplashView(
                        sakuraNamespace: sakuraNamespace,
                        sharedFlowerID: sharedFlowerID,
                        phase: launchPhase,
                        isFlowerDocked: isFlowerDocked,
                        onSkip: {
                            skipLaunchChoreography()
                        }
                    )
                    .zIndex(2)
                    .allowsHitTesting(launchPhase != .traveling && launchPhase != .landed)
                }
            }
            .onAppear {
                #if canImport(UIKit)
                appDelegate.environment = environment
                #endif
                startLaunchChoreographyIfNeeded()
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

    @MainActor
    private func startLaunchChoreographyIfNeeded() {
        guard !hasCompletedLaunchAnimation, launchTask == nil else { return }

        launchTask = Task { @MainActor in
            if reduceMotion {
                dockOpacity = 0
                try? await Task.sleep(for: .milliseconds(550))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    launchPhase = .traveling
                    if environment.isLiveSupabaseActive {
                        isFlowerDocked = true
                    }
                    dockOpacity = 1.0
                }
                try? await Task.sleep(for: .milliseconds(360))
                guard !Task.isCancelled else { return }
                launchPhase = .landed
                hasCompletedLaunchAnimation = true
                return
            }

            // Phase 1: Initial center loading hold & gentle float
            try? await Task.sleep(for: .milliseconds(620))
            guard !Task.isCancelled else { return }

            // Phase 2: Flower lift + brightening gold ring + ambient petals
            withAnimation(.easeInOut(duration: 0.48)) {
                launchPhase = .lifting
            }
            try? await Task.sleep(for: .milliseconds(460))
            guard !Task.isCancelled else { return }

            // Phase 3: Graceful 360-degree spin + subtle scale
            withAnimation(.easeInOut(duration: 0.72)) {
                launchPhase = .spinning
            }
            try? await Task.sleep(for: .milliseconds(720))
            guard !Task.isCancelled else { return }

            // Phase 4: Shared-element flight to exact center of bottom navigation dock
            withAnimation(.spring(response: 0.74, dampingFraction: 0.85, blendDuration: 0.14)) {
                launchPhase = .traveling
                if environment.isLiveSupabaseActive {
                    isFlowerDocked = true
                }
                dockOpacity = 1.0
            }
            try? await Task.sleep(for: .milliseconds(620))
            guard !Task.isCancelled else { return }

            // Phase 5 & 6: Dock landing ripple + tiny petal burst, then settle stationary
            launchPhase = .landed
            if environment.isLiveSupabaseActive {
                landingBurstTrigger += 1
            }
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }

            hasCompletedLaunchAnimation = true
        }
    }

    @MainActor
    private func skipLaunchChoreography() {
        launchTask?.cancel()
        launchTask = nil
        withAnimation(reduceMotion ? .easeInOut(duration: 0.28) : .spring(response: 0.56, dampingFraction: 0.86)) {
            launchPhase = .traveling
            if environment.isLiveSupabaseActive {
                isFlowerDocked = true
            }
            dockOpacity = 1.0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(380))
            launchPhase = .landed
            if environment.isLiveSupabaseActive && !reduceMotion {
                landingBurstTrigger += 1
            }
            hasCompletedLaunchAnimation = true
        }
    }
}
