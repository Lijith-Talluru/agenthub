import SwiftUI

enum SakuraLaunchPhase: Equatable {
    case loading
    case lifting
    case spinning
    case traveling
    case landed
}

struct SplashView: View {
    var phase: SakuraLaunchPhase
    var isFlowerDocked: Bool
    var dockTargetPoint: CGPoint?
    var onSkip: () -> Void

    @State private var gentleFloatOffset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var showSplashChrome: Bool {
        phase != .traveling && phase != .landed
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
        case .lifting: return 1.08
        case .spinning: return 1.18
        case .traveling, .landed: return dockTargetPoint != nil ? 0.50 : 0.72
        }
    }

    private var ringGlowIntensity: Double {
        switch phase {
        case .loading: return 0.55
        case .lifting, .spinning: return 0.96
        case .traveling, .landed: return 0.0
        }
    }

    private var petalOrbitVisible: Bool {
        !reduceMotion && (phase == .lifting || phase == .spinning)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let fallbackDockPoint = CGPoint(x: w * 0.5, y: h - geo.safeAreaInsets.bottom - 50)
            let resolvedDock = dockTargetPoint ?? fallbackDockPoint
            let hubBaseY = h * 0.50
            let flowerY: CGFloat = {
                switch phase {
                case .loading: return hubBaseY + (reduceMotion ? 0 : gentleFloatOffset)
                case .lifting, .spinning: return hubBaseY - 38
                case .traveling, .landed: return resolvedDock.y
                }
            }()
            let flowerX: CGFloat = (phase == .traveling || phase == .landed) ? resolvedDock.x : (w * 0.5)

            ZStack {
                // 1. Deep Midnight Sakura Backdrop & Branding Layer (fades out cleanly as flower flies)
                ZStack {
                    AppTheme.canvasBackground
                        .ignoresSafeArea()

                    Image(colorScheme == .dark ? "SakuraNightHero" : "SakuraWashiHero")
                        .resizable()
                        .scaledToFill()
                        .frame(width: w, height: h)
                        .clipped()
                        .ignoresSafeArea()
                        .opacity(0.90)

                    RadialGradient(
                        colors: [
                            AppTheme.nightIndigoSurface.opacity(0.32),
                            AppTheme.nightIndigoSurface.opacity(0.75)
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
                    .position(x: w * 0.5, y: hubBaseY - 122)

                    Text("Your Antigravity Command Center")
                        .font(.caption.weight(.medium))
                        .tracking(0.8)
                        .foregroundStyle(AppTheme.softWhite.opacity(0.76))
                        .position(x: w * 0.5, y: h - max(geo.safeAreaInsets.bottom, 20) - 34)
                }
                .opacity(showSplashChrome ? 1 : 0)
                .allowsHitTesting(false)

                // 2. Center Gold Circular Halo & Orbit Petals (at hub position before flight)
                ZStack {
                    ForEach(0..<6, id: \.self) { index in
                        let angle = Double(index) * 60 + (phase == .spinning ? 34 : 0)
                        Ellipse()
                            .fill(
                                LinearGradient(
                                    colors: [AppTheme.softWhite.opacity(0.9), AppTheme.sakuraPink],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 8.5, height: 4.8)
                            .rotationEffect(.degrees(angle + 25))
                            .offset(y: petalOrbitVisible ? -74 : -46)
                            .rotationEffect(.degrees(angle))
                            .opacity(petalOrbitVisible ? 0.88 : 0)
                    }

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    AppTheme.sakuraPink.opacity(0.28 * ringGlowIntensity),
                                    AppTheme.mutedGold.opacity(0.16 * ringGlowIntensity),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: 68
                            )
                        )
                        .frame(width: 128, height: 128)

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
                            lineWidth: phase == .lifting || phase == .spinning ? 2.2 : 1.6
                        )
                        .frame(width: 108, height: 108)
                        .shadow(color: AppTheme.champagneGold.opacity(0.5 * ringGlowIntensity), radius: 14, x: 0, y: 0)

                    Circle()
                        .strokeBorder(AppTheme.mutedGold.opacity(0.42), lineWidth: 0.9)
                        .frame(width: 90, height: 90)
                }
                .position(x: w * 0.5, y: phase == .loading ? hubBaseY : hubBaseY - 38)
                .opacity(showSplashChrome ? 1 : 0)
                .allowsHitTesting(false)

                // 3. The Single Continuous Sakura Flower Traveling from Splash Center -> Dock Medallion
                if !isFlowerDocked {
                    SakuraBlossomMark(size: 64)
                        .rotationEffect(.degrees(spinDegrees))
                        .scaleEffect(flowerScale)
                        .shadow(
                            color: AppTheme.sakuraPink.opacity(phase == .traveling ? 0.42 : 0.60),
                            radius: phase == .spinning ? 18 : 10,
                            x: 0,
                            y: 0
                        )
                        .position(x: flowerX, y: flowerY)
                        .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture {
            onSkip()
        }
        .onAppear {
            guard !reduceMotion, phase == .loading else { return }
            withAnimation(.easeInOut(duration: 1.35).repeatForever(autoreverses: true)) {
                gentleFloatOffset = 7
            }
        }
    }
}
