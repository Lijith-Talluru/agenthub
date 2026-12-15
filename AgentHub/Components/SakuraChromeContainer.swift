import SwiftUI

// MARK: - Editorial Japanese Sakura Marks & Emblems

/// Circular brush Enso ring wrapping a five-petal Sakura emblem (matching 1:1 Home Header logo).
struct SakuraEnsoEmblem: View {
    var size: CGFloat = 52
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Circle()
                .fill(colorScheme == .dark ? AppTheme.deepIndigo.opacity(0.9) : AppTheme.softWhite.opacity(0.75))
                .frame(width: size * 0.92, height: size * 0.92)

            Circle()
                .trim(from: 0.06, to: 0.94)
                .stroke(
                    AngularGradient(
                        colors: colorScheme == .dark
                            ? [AppTheme.mutedGold, AppTheme.sakuraPink.opacity(0.65), AppTheme.mutedGold]
                            : [AppTheme.inkBlack.opacity(0.88), AppTheme.warmBrown.opacity(0.75), AppTheme.mutedGold.opacity(0.85), AppTheme.inkBlack.opacity(0.82)],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: max(2.2, size * 0.065), lineCap: .round)
                )
                .rotationEffect(.degrees(-24))
                .frame(width: size, height: size)

            Circle()
                .trim(from: 0.12, to: 0.80)
                .stroke(AppTheme.mutedGold.opacity(0.45), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                .rotationEffect(.degrees(18))
                .frame(width: size * 0.84, height: size * 0.84)

            SakuraBlossomMark(size: size * 0.56)
        }
        .frame(width: size, height: size)
        .shadow(color: AppTheme.mutedGold.opacity(0.18), radius: 6, x: 0, y: 2)
    }
}

/// Luminous concentric gold halo + Sakura emblem inside Control Room dark-indigo card.
struct ControlRoomSakuraHalo: View {
    var size: CGFloat = 68

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            AppTheme.mutedGold.opacity(0.26),
                            AppTheme.sakuraPink.opacity(0.10),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 4,
                        endRadius: size * 0.72
                    )
                )
                .frame(width: size * 1.25, height: size * 1.25)

            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            AppTheme.mutedGold.opacity(0.95),
                            AppTheme.champagneGold.opacity(0.45),
                            AppTheme.sakuraPink.opacity(0.7),
                            AppTheme.mutedGold.opacity(0.9)
                        ],
                        center: .center
                    ),
                    lineWidth: 1.4
                )
                .frame(width: size, height: size)

            Circle()
                .strokeBorder(AppTheme.mutedGold.opacity(0.32), lineWidth: 0.8)
                .frame(width: size * 0.84, height: size * 0.84)

            SakuraBlossomMark(size: size * 0.54)
                .shadow(color: AppTheme.sakuraPink.opacity(0.45), radius: 8, x: 0, y: 0)
        }
        .frame(width: size, height: size)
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
        .init(id: 0, xFraction: 0.14, yBase: 0.12, size: 7.5, driftAmp: 14, speed: 0.22, rotationBase: -24, opacity: 0.62),
        .init(id: 1, xFraction: 0.28, yBase: 0.24, size: 6.0, driftAmp: 10, speed: 0.18, rotationBase: 18, opacity: 0.52),
        .init(id: 2, xFraction: 0.48, yBase: 0.08, size: 8.0, driftAmp: 18, speed: 0.25, rotationBase: -35, opacity: 0.58),
        .init(id: 3, xFraction: 0.67, yBase: 0.19, size: 6.5, driftAmp: 12, speed: 0.16, rotationBase: 28, opacity: 0.48),
        .init(id: 4, xFraction: 0.86, yBase: 0.34, size: 7.0, driftAmp: 11, speed: 0.21, rotationBase: -16, opacity: 0.50),
        .init(id: 5, xFraction: 0.72, yBase: 0.74, size: 6.5, driftAmp: 12, speed: 0.15, rotationBase: 38, opacity: 0.45),
        .init(id: 6, xFraction: 0.22, yBase: 0.80, size: 5.8, driftAmp: 9, speed: 0.19, rotationBase: -22, opacity: 0.42),
        .init(id: 7, xFraction: 0.54, yBase: 0.85, size: 7.2, driftAmp: 15, speed: 0.17, rotationBase: 14, opacity: 0.46)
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

/// Top Japanese Sakura + Mount Fuji + Chureito Pagoda canvas artwork (light washi or night indigo).
struct SakuraTopLandscape: View {
    var height: CGFloat = 310
    var opacity: Double = 0.94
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
                            .white.opacity(0.95),
                            .white.opacity(0.55),
                            .clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            // Soft left-side readability veil so typography over the left sakura canopy stays razor crisp
            LinearGradient(
                colors: [
                    AppTheme.canvasBackground.opacity(colorScheme == .dark ? 0.42 : 0.30),
                    AppTheme.canvasBackground.opacity(0.10),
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

/// Subtle Japanese Torii gate, misty Fuji silhouette, and blossom corners anchored behind scroll footer.
struct SakuraBottomLandscape: View {
    var height: CGFloat = 145
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                RadialGradient(
                    colors: [
                        AppTheme.mutedGold.opacity(colorScheme == .dark ? 0.14 : 0.16),
                        AppTheme.sakuraPink.opacity(0.10),
                        Color.clear
                    ],
                    center: .init(x: 0.72, y: 0.55),
                    startRadius: 8,
                    endRadius: w * 0.58
                )

                Path { path in
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h * 0.72))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.56, y: h * 0.68),
                        control: CGPoint(x: w * 0.28, y: h * 0.76)
                    )
                    path.addQuadCurve(
                        to: CGPoint(x: w, y: h * 0.56),
                        control: CGPoint(x: w * 0.84, y: h * 0.56)
                    )
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                }
                .fill(AppTheme.sakuraPink.opacity(colorScheme == .dark ? 0.08 : 0.12))

                ToriiGateMark()
                    .frame(width: 58, height: 54)
                    .opacity(colorScheme == .dark ? 0.26 : 0.28)
                    .position(x: w * 0.84, y: h - 38)

                HStack {
                    HStack(spacing: 5) {
                        SakuraBlossomMark(size: 14).opacity(0.42)
                        SakuraBlossomMark(size: 10).opacity(0.28).offset(y: 5)
                    }
                    .padding(.leading, 18)
                    Spacer()
                    HStack(spacing: 5) {
                        SakuraBlossomMark(size: 10).opacity(0.28).offset(y: 4)
                        SakuraBlossomMark(size: 14).opacity(0.42)
                    }
                    .padding(.trailing, 18)
                }
                .padding(.bottom, 14)
            }
            .mask(
                LinearGradient(
                    colors: [.clear, .white.opacity(0.7), .white],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

private struct ToriiGateMark: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h * 0.16))
                    p.addQuadCurve(to: CGPoint(x: w, y: h * 0.16), control: CGPoint(x: w * 0.5, y: h * 0.24))
                    p.addLine(to: CGPoint(x: w * 0.94, y: h * 0.26))
                    p.addQuadCurve(to: CGPoint(x: w * 0.06, y: h * 0.26), control: CGPoint(x: w * 0.5, y: h * 0.30))
                    p.closeSubpath()
                }
                .fill(AppTheme.vermilionRed)

                RoundedRectangle(cornerRadius: 2)
                    .fill(AppTheme.vermilionRed)
                    .frame(width: w * 0.78, height: h * 0.08)
                    .position(x: w * 0.5, y: h * 0.42)

                Rectangle()
                    .fill(AppTheme.vermilionRed)
                    .frame(width: w * 0.09, height: h * 0.16)
                    .position(x: w * 0.5, y: h * 0.33)

                RoundedRectangle(cornerRadius: 2)
                    .fill(AppTheme.vermilionRed)
                    .frame(width: w * 0.11, height: h * 0.76)
                    .position(x: w * 0.27, y: h * 0.62)

                RoundedRectangle(cornerRadius: 2)
                    .fill(AppTheme.vermilionRed)
                    .frame(width: w * 0.11, height: h * 0.76)
                    .position(x: w * 0.73, y: h * 0.62)
            }
        }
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
                    path.move(to: CGPoint(x: w * 0.74, y: 0))
                    path.addQuadCurve(to: CGPoint(x: w * 0.95, y: h * 0.55), control: CGPoint(x: w * 0.86, y: h * 0.28))
                }
                .stroke(AppTheme.warmBrown.opacity(0.24), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

                SakuraBlossomMark(size: 16).opacity(0.55).position(x: w * 0.18, y: h * 0.24)
                SakuraBlossomMark(size: 12).opacity(0.42).position(x: w * 0.42, y: h * 0.46)
                SakuraBlossomMark(size: 18).opacity(0.52).position(x: w * 0.88, y: h * 0.34)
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

/// Primary Japanese Sakura Edition scaffold with Washi/Indigo landscape canvas and gentle falling petals.
struct SakuraScreenScaffold<Content: View>: View {
    var topHeight: CGFloat = 310
    var topOpacity: Double = 0.92
    var bottomHeight: CGFloat = 140
    var showPetals: Bool = true
    let content: Content

    init(
        topHeight: CGFloat = 310,
        topOpacity: Double = 0.92,
        bottomHeight: CGFloat = 140,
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
    var archWidth: CGFloat = 94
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
    let onCenterCommandTap: () -> Void

    var body: some View {
        ZStack(alignment: .top) {
            // Deep Japanese Indigo curved bar spanning down cleanly into bottom home-indicator safe area
            ZStack(alignment: .top) {
                ArchDockShape(archWidth: 96, archRise: 16, cornerRadius: 26)
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.deepIndigo, AppTheme.nightIndigoSurface],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .ignoresSafeArea(edges: .bottom)

                ArchDockShape(archWidth: 96, archRise: 16, cornerRadius: 26)
                    .stroke(
                        LinearGradient(
                            colors: [
                                AppTheme.mutedGold.opacity(0.28),
                                AppTheme.mutedGold.opacity(0.75),
                                AppTheme.mutedGold.opacity(0.28)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1.1
                    )
            }
            .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: -3)
            .frame(height: 76)

            // 4 Tabs + Center Spacer for Medallion
            HStack(spacing: 0) {
                dockTabItem(tab: .home, title: "Home", symbol: "house", selectedSymbol: "house.fill", badgeCount: 0)
                dockTabItem(tab: .projects, title: "Projects", symbol: "square.grid.2x2", selectedSymbol: "square.grid.2x2.fill", badgeCount: pendingApprovalsCount)

                Spacer(minLength: 74)
                    .frame(width: 78)

                dockTabItem(tab: .voice, title: "Voice", symbol: "waveform", selectedSymbol: "waveform", badgeCount: isRecordingVoice ? 1 : 0)
                dockTabItem(tab: .settings, title: "Settings", symbol: "gearshape", selectedSymbol: "gearshape.fill", badgeCount: 0)
            }
            .padding(.horizontal, 10)
            .padding(.top, 22)

            // Raised Center Sakura Medallion (Quick Prompt & Control Composer)
            Button(action: onCenterCommandTap) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [AppTheme.nightIndigoCard, AppTheme.deepIndigo],
                                center: .center,
                                startRadius: 4,
                                endRadius: 28
                            )
                        )
                        .frame(width: 54, height: 54)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [AppTheme.champagneGold, AppTheme.mutedGold],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.7
                                )
                        )
                        .shadow(color: AppTheme.mutedGold.opacity(0.32), radius: 8, x: 0, y: 3)

                    SakuraBlossomMark(size: 30)
                }
            }
            .buttonStyle(.plain)
            .offset(y: -4)
            .accessibilityLabel("Quick Command Composer")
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
                    .foregroundStyle(isSelected ? AppTheme.softWhite : AppTheme.softWhite.opacity(0.65))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                RadialGradient(
                                    colors: [AppTheme.sakuraPink.opacity(0.24), AppTheme.sakuraPink.opacity(0.03)],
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
                        .frame(width: 22, height: 2)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
