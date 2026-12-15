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

    @State private var environment = AppEnvironment()
    @State private var hasCompletedLaunchAnimation = false
    @State private var launchPhase: SakuraLaunchPhase = .loading
    @State private var isFlowerDocked = false
    @State private var dockOpacity: Double = 0.0
    @State private var landingBurstTrigger: Int = 0
    @State private var dockMedallionCenter: CGPoint?
    @State private var launchTask: Task<Void, Never>?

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
                        phase: launchPhase,
                        isFlowerDocked: isFlowerDocked,
                        dockTargetPoint: dockMedallionCenter,
                        onSkip: {
                            skipLaunchChoreography()
                        }
                    )
                    .zIndex(2)
                    .allowsHitTesting(launchPhase != .traveling && launchPhase != .landed)
                }
            }
            .coordinateSpace(name: "SparkFlowLaunchRoot")
            .onPreferenceChange(DockEmblemCenterKey.self) { point in
                if let point {
                    dockMedallionCenter = point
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
                    try? await Task.sleep(for: .seconds(30))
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
                    dockOpacity = 1.0
                }
                try? await Task.sleep(for: .milliseconds(360))
                guard !Task.isCancelled else { return }
                if environment.isLiveSupabaseActive {
                    isFlowerDocked = true
                }
                launchPhase = .landed
                hasCompletedLaunchAnimation = true
                return
            }

            // Phase 1: Initial loading hold with gentle float & glowing gold halo
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }

            // Phase 2: Gentle flower lift + brighter gold halo + orbit petals
            withAnimation(.easeInOut(duration: 0.50)) {
                launchPhase = .lifting
            }
            try? await Task.sleep(for: .milliseconds(480))
            guard !Task.isCancelled else { return }

            // Phase 3: Smooth 360-degree spin + subtle scale swell
            withAnimation(.easeInOut(duration: 0.72)) {
                launchPhase = .spinning
            }
            try? await Task.sleep(for: .milliseconds(720))
            guard !Task.isCancelled else { return }

            // Phase 4: Continuous spring flight directly to measured dock medallion coordinate + fade dock in
            withAnimation(.spring(response: 0.74, dampingFraction: 0.86, blendDuration: 0.12)) {
                launchPhase = .traveling
                dockOpacity = 1.0
            }
            try? await Task.sleep(for: .milliseconds(720))
            guard !Task.isCancelled else { return }

            // Phase 5 & 6: Hand off seamlessly at exact resting coordinate + golden ripple & petal burst
            launchPhase = .landed
            if environment.isLiveSupabaseActive {
                isFlowerDocked = true
                landingBurstTrigger += 1
            }
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled else { return }

            hasCompletedLaunchAnimation = true
        }
    }

    @MainActor
    private func skipLaunchChoreography() {
        launchTask?.cancel()
        launchTask = nil
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.52, dampingFraction: 0.86)) {
            launchPhase = .traveling
            dockOpacity = 1.0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(480))
            launchPhase = .landed
            if environment.isLiveSupabaseActive {
                isFlowerDocked = true
                if !reduceMotion {
                    landingBurstTrigger += 1
                }
            }
            hasCompletedLaunchAnimation = true
        }
    }
}
