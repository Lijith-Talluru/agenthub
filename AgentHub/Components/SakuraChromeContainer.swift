import SwiftUI

// MARK: - Editorial Japanese Sakura Marks & Emblems

/// Circular midnight brush Enso ring with fine gold calligraphy stroke wrapping the notched Sakura emblem.
struct SakuraEnsoEmblem: View {
    var size: CGFloat = 56
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: colorScheme == .dark
                            ? [AppTheme.deepIndigo, AppTheme.nightIndigoSurface]
                            : [AppTheme.softWhite.opacity(0.9), AppTheme.warmIvory],
                        center: .center,
                        startRadius: 4,
                        endRadius: size * 0.5
                    )
                )
                .frame(width: size * 0.90, height: size * 0.90)

            Circle()
                .trim(from: 0.05, to: 0.94)
                .stroke(
                    AngularGradient(
                        colors: [
                            AppTheme.champagneGold,
                            AppTheme.mutedGold,
                            AppTheme.sakuraPink.opacity(0.75),
                            AppTheme.champagneGold
                        ],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: max(2.2, size * 0.055), lineCap: .round)
                )
                .rotationEffect(.degrees(-22))
                .frame(width: size, height: size)

            Circle()
                .trim(from: 0.14, to: 0.82)
                .stroke(AppTheme.mutedGold.opacity(0.55), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                .rotationEffect(.degrees(22))
                .frame(width: size * 0.84, height: size * 0.84)

            SakuraBlossomMark(size: size * 0.58)
                .shadow(color: AppTheme.sakuraPink.opacity(0.45), radius: 6, x: 0, y: 0)
        }
        .frame(width: size, height: size)
        .shadow(color: AppTheme.mutedGold.opacity(0.28), radius: 8, x: 0, y: 2)
    }
}

/// Luminous multi-ring gold halo + delicate star glints around the Control Room Sakura emblem.
struct ControlRoomSakuraHalo: View {
    var size: CGFloat = 74

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            AppTheme.sakuraPink.opacity(0.24),
                            AppTheme.mutedGold.opacity(0.18),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 6,
                        endRadius: size * 0.72
                    )
                )
                .frame(width: size * 1.25, height: size * 1.25)

            Circle()
                .trim(from: 0.04, to: 0.90)
                .stroke(
                    AngularGradient(
                        colors: [
                            AppTheme.champagneGold,
                            AppTheme.mutedGold.opacity(0.28),
                            AppTheme.sakuraPink.opacity(0.85),
                            AppTheme.champagneGold
                        ],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-32))
                .frame(width: size, height: size)

            Circle()
                .strokeBorder(AppTheme.mutedGold.opacity(0.45), lineWidth: 0.9)
                .frame(width: size * 0.82, height: size * 0.82)

            Circle()
                .trim(from: 0.12, to: 0.68)
                .stroke(AppTheme.champagneGold.opacity(0.65), style: StrokeStyle(lineWidth: 0.9, lineCap: .round))
                .rotationEffect(.degrees(140))
                .frame(width: size * 1.09, height: size * 1.09)

            // Tiny golden starlight flecks
            Image(systemName: "sparkle")
                .font(.system(size: 9))
                .foregroundStyle(AppTheme.champagneGold)
                .offset(x: size * 0.42, y: -size * 0.34)

            Image(systemName: "sparkle")
                .font(.system(size: 7))
                .foregroundStyle(AppTheme.sakuraPink)
                .offset(x: -size * 0.44, y: size * 0.30)

            SakuraBlossomMark(size: size * 0.56)
                .shadow(color: AppTheme.sakuraPink.opacity(0.55), radius: 10, x: 0, y: 0)
        }
        .frame(width: size, height: size)
    }
}

/// Delicate curved golden horizon filigree separating the hero scene from cards below.
struct SakuraHeroHorizonWave: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { path in
                path.move(to: CGPoint(x: 0, y: h * 0.72))
                path.addCurve(
                    to: CGPoint(x: w, y: h * 0.25),
                    control1: CGPoint(x: w * 0.34, y: h * 0.05),
                    control2: CGPoint(x: w * 0.68, y: h * 0.98)
                )
            }
            .stroke(
                LinearGradient(
                    colors: [
                        AppTheme.mutedGold.opacity(0.08),
                        AppTheme.champagneGold.opacity(0.75),
                        AppTheme.sakuraPink.opacity(0.45),
                        AppTheme.mutedGold.opacity(0.15)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                lineWidth: 1.15
            )
        }
        .frame(height: 16)
        .allowsHitTesting(false)
    }
}

/// Subtle Japanese Seigaiha (concentric fan wave arcs) filigree for bottom corners behind the curved dock.
struct SeigaihaGoldCorners: View {
    var body: some View {
        HStack {
            seigaihaCluster
            Spacer()
            seigaihaCluster
                .scaleEffect(x: -1, y: 1)
        }
        .frame(height: 82)
        .allowsHitTesting(false)
    }

    private var seigaihaCluster: some View {
        ZStack(alignment: .bottomLeading) {
            ForEach(0..<4, id: \.self) { ring in
                Circle()
                    .stroke(AppTheme.mutedGold.opacity(0.28 - Double(ring) * 0.04), lineWidth: 0.9)
                    .frame(width: CGFloat(34 + ring * 20), height: CGFloat(34 + ring * 20))
                    .offset(x: -10, y: 16)
            }
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .stroke(AppTheme.mutedGold.opacity(0.22 - Double(ring) * 0.04), lineWidth: 0.8)
                    .frame(width: CGFloat(28 + ring * 18), height: CGFloat(28 + ring * 18))
                    .offset(x: 24, y: 24)
            }
        }
        .frame(width: 90, height: 82)
        .clipped()
    }
}

/// Delicate falling Sakura petals that animate smoothly only when Reduce Motion is disabled.
struct DriftingSakuraPetalsView: View {
    var petalCount: Int = 8
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct PetalSeed: Identifiable {
        let id: Int
        let xFraction: Double
        let yBase: Double
        let size: CGFloat
        let driftAmp: Double
        let speed: Double
        let rotationBase: Double
        let opacity: Double
    }

    private let seeds: [PetalSeed] = [
        .init(id: 0, xFraction: 0.14, yBase: 0.12, size: 7.5, driftAmp: 14, speed: 0.22, rotationBase: -24, opacity: 0.65),
        .init(id: 1, xFraction: 0.28, yBase: 0.24, size: 6.0, driftAmp: 10, speed: 0.18, rotationBase: 18, opacity: 0.55),
        .init(id: 2, xFraction: 0.48, yBase: 0.08, size: 8.0, driftAmp: 18, speed: 0.25, rotationBase: -35, opacity: 0.60),
        .init(id: 3, xFraction: 0.67, yBase: 0.19, size: 6.5, driftAmp: 12, speed: 0.16, rotationBase: 28, opacity: 0.50),
        .init(id: 4, xFraction: 0.86, yBase: 0.34, size: 7.0, driftAmp: 11, speed: 0.21, rotationBase: -16, opacity: 0.52),
        .init(id: 5, xFraction: 0.72, yBase: 0.74, size: 6.5, driftAmp: 12, speed: 0.15, rotationBase: 38, opacity: 0.48),
        .init(id: 6, xFraction: 0.22, yBase: 0.80, size: 5.8, driftAmp: 9, speed: 0.19, rotationBase: -22, opacity: 0.45),
        .init(id: 7, xFraction: 0.54, yBase: 0.85, size: 7.2, driftAmp: 15, speed: 0.17, rotationBase: 14, opacity: 0.48)
    ]

    var body: some View {
        if reduceMotion {
            petalLayer(elapsed: 0)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                let elapsed = context.date.timeIntervalSinceReferenceDate
                petalLayer(elapsed: elapsed)
            }
        }
    }

    private func petalLayer(elapsed: TimeInterval) -> some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                ForEach(seeds.prefix(petalCount)) { seed in
                    let dx = reduceMotion ? 0 : sin(elapsed * seed.speed * 2.2 + Double(seed.id)) * seed.driftAmp
                    let dy = reduceMotion ? 0 : cos(elapsed * seed.speed * 1.4 + Double(seed.id)) * 8
                    let rot = reduceMotion ? seed.rotationBase : seed.rotationBase + sin(elapsed * seed.speed + Double(seed.id)) * 18

                    Ellipse()
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.996, green: 0.85, blue: 0.89), AppTheme.sakuraPink],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: seed.size, height: seed.size * 0.56)
                        .rotationEffect(.degrees(rot))
                        .opacity(seed.opacity)
                        .position(
                            x: w * seed.xFraction + dx,
                            y: h * seed.yBase + dy
                        )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Ambient Japanese Sakura Landscapes

/// Rich top Japanese Midnight / Washi Sakura + Mount Fuji + Moon + Torii + Pagoda backdrop.
struct SakuraTopLandscape: View {
    var height: CGFloat = 415
    var opacity: Double = 0.98
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .top) {
            Image(colorScheme == .dark ? "SakuraNightHero" : "SakuraWashiHero")
                .resizable()
                .scaledToFill()
                .frame(height: height)
                .clipped()
                .opacity(opacity)
                .mask(
                    LinearGradient(
                        colors: [
                            .white,
                            .white,
                            .white.opacity(0.88),
                            .white.opacity(0.45),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            // Crisp left readability glaze without washing out Moon, Fuji, Torii, or Pagoda on right
            LinearGradient(
                colors: [
                    AppTheme.canvasBackground.opacity(colorScheme == .dark ? 0.34 : 0.24),
                    AppTheme.canvasBackground.opacity(0.06),
                    Color.clear
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: height)
        }
        .frame(height: height)
        .clipped()
        .allowsHitTesting(false)
    }
}

/// Subtle Japanese Torii/blossom wash & Seigaiha golden waves anchored behind scroll footer.
struct SakuraBottomLandscape: View {
    var height: CGFloat = 140
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                RadialGradient(
                    colors: [
                        AppTheme.sakuraPink.opacity(colorScheme == .dark ? 0.12 : 0.14),
                        AppTheme.mutedGold.opacity(0.08),
                        Color.clear
                    ],
                    center: .init(x: 0.5, y: 0.7),
                    startRadius: 12,
                    endRadius: w * 0.65
                )

                if colorScheme == .dark {
                    SeigaihaGoldCorners()
                }
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

struct SakuraBranchOverlay: View {
    var flipped: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h * 0.12))
                    path.addQuadCurve(to: CGPoint(x: w * 0.45, y: h * 0.46), control: CGPoint(x: w * 0.24, y: h * 0.22))
                }
                .stroke(AppTheme.warmBrown.opacity(0.24), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                SakuraBlossomMark(size: 16).opacity(0.55).position(x: w * 0.18, y: h * 0.24)
            }
            .scaleEffect(x: flipped ? -1 : 1, y: 1)
        }
        .allowsHitTesting(false)
    }
}

struct SakuraTopWatermark: View {
    var height: CGFloat = 175
    var opacity: Double = 0.55

    var body: some View {
        SakuraTopLandscape(height: height, opacity: opacity)
    }
}

/// Primary Japanese Sakura Edition scaffold rendering deep Midnight Indigo / Washi canvas and ambient landscape.
struct SakuraScreenScaffold<Content: View>: View {
    var topHeight: CGFloat = 415
    var topOpacity: Double = 0.98
    var bottomHeight: CGFloat = 135
    var showPetals: Bool = true
    let content: Content

    init(
        topHeight: CGFloat = 415,
        topOpacity: Double = 0.98,
        bottomHeight: CGFloat = 135,
        showPetals: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.topHeight = topHeight
        self.topOpacity = topOpacity
        self.bottomHeight = bottomHeight
        self.showPetals = showPetals
        self.content = content()
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {
                SakuraTopLandscape(height: topHeight, opacity: topOpacity)
                Spacer(minLength: 0)
                SakuraBottomLandscape(height: bottomHeight)
            }
            .ignoresSafeArea(edges: [.top, .bottom])
            .allowsHitTesting(false)

            if showPetals {
                DriftingSakuraPetalsView(petalCount: 6)
                    .ignoresSafeArea()
            }

            content
        }
    }
}

// MARK: - Dark Indigo Curved Bottom Dock (1:1 Reference Match)

struct ArchDockShape: Shape {
    var archWidth: CGFloat = 96
    var archRise: CGFloat = 16
    var cornerRadius: CGFloat = 26

    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let midX = w * 0.5
        let halfArch = archWidth * 0.5

        var path = Path()
        path.move(to: CGPoint(x: 0, y: cornerRadius + archRise))
        path.addQuadCurve(
            to: CGPoint(x: cornerRadius, y: archRise),
            control: CGPoint(x: 0, y: archRise)
        )
        path.addLine(to: CGPoint(x: midX - halfArch, y: archRise))
        path.addCurve(
            to: CGPoint(x: midX, y: 0),
            control1: CGPoint(x: midX - halfArch * 0.52, y: archRise),
            control2: CGPoint(x: midX - halfArch * 0.34, y: 0)
        )
        path.addCurve(
            to: CGPoint(x: midX + halfArch, y: archRise),
            control1: CGPoint(x: midX + halfArch * 0.34, y: 0),
            control2: CGPoint(x: midX + halfArch * 0.52, y: archRise)
        )
        path.addLine(to: CGPoint(x: w - cornerRadius, y: archRise))
        path.addQuadCurve(
            to: CGPoint(x: w, y: cornerRadius + archRise),
            control: CGPoint(x: w, y: archRise)
        )
        path.addLine(to: CGPoint(x: w, y: h))
        path.addLine(to: CGPoint(x: 0, y: h))
        path.closeSubpath()
        return path
    }
}

struct SakuraCurvedDockBar: View {
    @Binding var selectedTab: RootTab
    let pendingApprovalsCount: Int
    let isRecordingVoice: Bool
    var sakuraNamespace: Namespace.ID
    var sharedFlowerID: String = "sparkflow.shared.sakura"
    var showCenterFlower: Bool = true
    var landingBurstTrigger: Int = 0
    let onCenterCommandTap: () -> Void

    @State private var rippleScale: CGFloat = 0.85
    @State private var rippleOpacity: Double = 0
    @State private var burstRadius: CGFloat = 14
    @State private var burstOpacity: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                ArchDockShape(archWidth: 98, archRise: 16, cornerRadius: 26)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.133, green: 0.145, blue: 0.239).opacity(0.96),
                                AppTheme.nightIndigoSurface.opacity(0.98)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .ignoresSafeArea(edges: .bottom)

                ArchDockShape(archWidth: 98, archRise: 16, cornerRadius: 26)
                    .stroke(
                        LinearGradient(
                            colors: [
                                AppTheme.mutedGold.opacity(0.24),
                                AppTheme.champagneGold.opacity(0.85),
                                AppTheme.mutedGold.opacity(0.24)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1.15
                    )
            }
            .shadow(color: Color.black.opacity(0.35), radius: 16, x: 0, y: -4)
            .frame(height: 78)

            HStack(spacing: 0) {
                dockTabItem(tab: .home, title: "Home", symbol: "house", selectedSymbol: "house.fill", badgeCount: 0)
                dockTabItem(tab: .projects, title: "Projects", symbol: "square.grid.2x2", selectedSymbol: "square.grid.2x2.fill", badgeCount: pendingApprovalsCount)

                Spacer(minLength: 76)
                    .frame(width: 80)

                dockTabItem(tab: .voice, title: "Voice", symbol: "waveform", selectedSymbol: "waveform", badgeCount: isRecordingVoice ? 1 : 0)
                dockTabItem(tab: .settings, title: "Settings", symbol: "gearshape", selectedSymbol: "gearshape.fill", badgeCount: 0)
            }
            .padding(.horizontal, 10)
            .padding(.top, 22)

            Button(action: onCenterCommandTap) {
                ZStack {
                    // One-shot golden ripple when loading Sakura lands
                    Circle()
                        .stroke(AppTheme.champagneGold.opacity(rippleOpacity), lineWidth: 1.8)
                        .frame(width: 56, height: 56)
                        .scaleEffect(rippleScale)
                        .allowsHitTesting(false)

                    // Subtle tiny 5-petal burst around emblem on landing
                    ForEach(0..<5, id: \.self) { idx in
                        Ellipse()
                            .fill(AppTheme.sakuraPink.opacity(burstOpacity))
                            .frame(width: 6.5, height: 4)
                            .rotationEffect(.degrees(Double(idx) * 72 + 25))
                            .offset(y: -burstRadius)
                            .rotationEffect(.degrees(Double(idx) * 72))
                    }
                    .allowsHitTesting(false)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(red: 0.18, green: 0.19, blue: 0.31), AppTheme.nightIndigoSurface],
                                center: .center,
                                startRadius: 4,
                                endRadius: 29
                            )
                        )
                        .frame(width: 56, height: 56)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [AppTheme.champagneGold, AppTheme.mutedGold, AppTheme.sakuraPink.opacity(0.75)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.85
                                )
                        )
                        .shadow(color: AppTheme.mutedGold.opacity(0.36), radius: 10, x: 0, y: 2)

                    if showCenterFlower {
                        SakuraBlossomMark(size: 32)
                            .shadow(color: AppTheme.sakuraPink.opacity(0.42), radius: 6, x: 0, y: 0)
                            .matchedGeometryEffect(id: sharedFlowerID, in: sakuraNamespace)
                    } else {
                        Color.clear
                            .frame(width: 32, height: 32)
                    }
                }
            }
            .buttonStyle(.plain)
            .offset(y: -5)
            .accessibilityLabel("Quick Command Composer")
            .onChange(of: landingBurstTrigger) { _, newValue in
                guard newValue > 0, !reduceMotion else { return }
                rippleScale = 0.92
                rippleOpacity = 0.9
                burstRadius = 22
                burstOpacity = 0.88
                withAnimation(.easeOut(duration: 0.65)) {
                    rippleScale = 1.95
                    rippleOpacity = 0
                    burstRadius = 46
                    burstOpacity = 0
                }
            }
        }
        .frame(height: 78)
    }

    private func dockTabItem(tab: RootTab, title: String, symbol: String, selectedSymbol: String, badgeCount: Int) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: isSelected ? selectedSymbol : symbol)
                        .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? AppTheme.sakuraPink : AppTheme.softWhite.opacity(0.68))

                    if badgeCount > 0 {
                        Circle()
                            .fill(AppTheme.vermilionRed)
                            .frame(width: 7, height: 7)
                            .offset(x: 4, y: -2)
                    }
                }
                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? AppTheme.softWhite : AppTheme.softWhite.opacity(0.66))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                RadialGradient(
                                    colors: [AppTheme.sakuraPink.opacity(0.28), AppTheme.sakuraPink.opacity(0.02)],
                                    center: .center,
                                    startRadius: 2,
                                    endRadius: 38
                                )
                            )
                    }
                }
            )
            .overlay(alignment: .bottom) {
                if isSelected {
                    Capsule()
                        .fill(AppTheme.sakuraPink)
                        .frame(width: 24, height: 2)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
