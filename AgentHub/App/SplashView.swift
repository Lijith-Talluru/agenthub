import SwiftUI

enum SakuraLaunchPhase: Equatable {
    case loading
    case lifting
    case spinning
    case traveling
    case landed
}

struct SplashView: View {
    var sakuraNamespace: Namespace.ID
    var sharedFlowerID: String = "sparkflow.shared.sakura"
    var phase: SakuraLaunchPhase
    var isFlowerDocked: Bool
    var onSkip: () -> Void

    @State private var gentleFloatY: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var showBackdropAndBranding: Bool {
        phase != .traveling && phase != .landed
    }

    private var liftPadding: CGFloat {
        switch phase {
        case .lifting, .spinning: return 34
        case .loading, .traveling, .landed: return 0
        }
    }

    private var spinDegrees: Double {
        switch phase {
        case .spinning, .traveling, .landed: return 360
        case .loading, .lifting: return 0
        }
    }

    private var flowerScale: CGFloat {
        switch phase {
        case .loading: return 1.0
        case .lifting: return 1.06
        case .spinning: return 1.15
        case .traveling, .landed: return 1.0
        }
    }

    private var ringGlowIntensity: Double {
        switch phase {
        case .loading: return 0.55
        case .lifting, .spinning: return 0.95
        case .traveling, .landed: return 0.0
        }
    }

    private var petalOrbitVisible: Bool {
        !reduceMotion && (phase == .lifting || phase == .spinning)
    }

    var body: some View {
        ZStack {
            // 1. Japanese Sakura Night Hero Canvas (fades smoothly during flight)
            ZStack {
                AppTheme.canvasBackground
                    .ignoresSafeArea()

                Image(colorScheme == .dark ? "SakuraNightHero" : "SakuraWashiHero")
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                    .opacity(0.90)

                RadialGradient(
                    colors: [
                        AppTheme.nightIndigoSurface.opacity(0.32),
                        AppTheme.nightIndigoSurface.opacity(0.72)
                    ],
                    center: .center,
                    startRadius: 70,
                    endRadius: 420
                )
                .ignoresSafeArea()

                VStack {
                    Spacer()
                    SeigaihaGoldCorners()
                        .opacity(0.75)
                }
                .ignoresSafeArea(edges: .bottom)
            }
            .opacity(showBackdropAndBranding ? 1 : 0)
            .allowsHitTesting(false)

            // 2. Centered Flower + Gold Halo + Branding Layout
            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 6) {
                    Text("SparkFlow")
                        .font(AppTheme.editorialFont(size: 38, weight: .bold))
                        .tracking(0.4)
                        .foregroundStyle(AppTheme.softWhite)
                        .shadow(color: Color.black.opacity(0.45), radius: 8, x: 0, y: 2)

                    Text("スパークフロー")
                        .font(.system(size: 13.5, weight: .medium))
                        .tracking(2.4)
                        .foregroundStyle(AppTheme.champagneGold)
                }
                .padding(.bottom, 28)
                .opacity(showBackdropAndBranding ? 1 : 0)

                // Shared Sakura Flower Hero Hub
                ZStack {
                    // Ambient petals orbiting softly during lift & spin
                    ForEach(0..<6, id: \.self) { index in
                        let angle = Double(index) * 60 + (phase == .spinning ? 32 : 0)
                        Ellipse()
                            .fill(
                                LinearGradient(
                                    colors: [AppTheme.softWhite.opacity(0.85), AppTheme.sakuraPink],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 8, height: 4.5)
                            .rotationEffect(.degrees(angle + 25))
                            .offset(y: petalOrbitVisible ? -74 : -46)
                            .rotationEffect(.degrees(angle))
                            .opacity(petalOrbitVisible ? 0.85 : 0)
                    }

                    // Gold circular outline glowing gently
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    AppTheme.sakuraPink.opacity(0.24 * ringGlowIntensity),
                                    AppTheme.mutedGold.opacity(0.14 * ringGlowIntensity),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 68
                            )
                        )
                        .frame(width: 124, height: 124)
                        .opacity(showBackdropAndBranding ? 1 : 0)

                    Circle()
                        .strokeBorder(
                            AngularGradient(
                                colors: [
                                    AppTheme.champagneGold,
                                    AppTheme.mutedGold.opacity(0.35),
                                    AppTheme.sakuraPink.opacity(0.85),
                                    AppTheme.champagneGold
                                ],
                                center: .center
                            ),
                            lineWidth: phase == .lifting || phase == .spinning ? 2.1 : 1.5
                        )
                        .frame(width: 106, height: 106)
                        .shadow(color: AppTheme.champagneGold.opacity(0.45 * ringGlowIntensity), radius: 12, x: 0, y: 0)
                        .opacity(showBackdropAndBranding ? 1 : 0)

                    Circle()
                        .strokeBorder(AppTheme.mutedGold.opacity(0.38), lineWidth: 0.9)
                        .frame(width: 90, height: 90)
                        .opacity(showBackdropAndBranding ? 1 : 0)

                    // Single Continuous Sakura Emblem Shared Across Splash -> Dock
                    if !isFlowerDocked {
                        SakuraBlossomMark(size: 62)
                            .rotationEffect(.degrees(spinDegrees))
                            .scaleEffect(flowerScale)
                            .shadow(
                                color: AppTheme.sakuraPink.opacity(0.55 * ringGlowIntensity),
                                radius: phase == .spinning ? 16 : 10,
                                x: 0,
                                y: 0
                            )
                            .matchedGeometryEffect(id: sharedFlowerID, in: sakuraNamespace)
                    } else {
                        Color.clear
                            .frame(width: 62, height: 62)
                    }
                }
                .frame(width: 140, height: 140)
                .padding(.bottom, liftPadding + (phase == .loading ? gentleFloatY : 0))

                Spacer()

                Text("Your Antigravity Command Center")
                    .font(.caption.weight(.medium))
                    .tracking(0.8)
                    .foregroundStyle(AppTheme.softWhite.opacity(0.74))
                    .padding(.bottom, 42)
                    .opacity(showBackdropAndBranding ? 1 : 0)
            }
            .padding(.horizontal, 24)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onSkip()
        }
        .onAppear {
            guard !reduceMotion, phase == .loading else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                gentleFloatY = 7
            }
        }
    }
}
