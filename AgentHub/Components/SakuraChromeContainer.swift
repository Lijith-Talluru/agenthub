import SwiftUI

/// Subtle Japanese Sakura tree canopy, extending branches, pink blossoms, and drifting petals.
struct SakuraBranchOverlay: View {
    var flipped: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: w * 0.34, y: 0))
                    path.addQuadCurve(
                        to: CGPoint(x: w, y: h * 0.44),
                        control: CGPoint(x: w * 0.68, y: h * 0.34)
                    )
                    path.move(to: CGPoint(x: w * 0.64, y: h * 0.24))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.44, y: h * 0.56),
                        control: CGPoint(x: w * 0.56, y: h * 0.38)
                    )
                    path.move(to: CGPoint(x: w * 0.82, y: h * 0.35))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.68, y: h * 0.72),
                        control: CGPoint(x: w * 0.77, y: h * 0.54)
                    )
                    // Left canopy accent bough
                    path.move(to: CGPoint(x: 0, y: h * 0.16))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.24, y: h * 0.42),
                        control: CGPoint(x: w * 0.14, y: h * 0.24)
                    )
                }
                .stroke(
                    AppTheme.warmBrown.opacity(0.28),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                )

                // Soft sunlight aura behind canopy
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [AppTheme.softGold.opacity(0.24), AppTheme.softGold.opacity(0.0)],
                            center: .center,
                            startRadius: 4,
                            endRadius: w * 0.36
                        )
                    )
                    .frame(width: w * 0.7, height: w * 0.7)
                    .position(x: w * 0.86, y: h * 0.12)

                // Blossom canopy clusters
                SakuraBlossomMark(size: 20).opacity(0.68).position(x: w * 0.52, y: h * 0.12)
                SakuraBlossomMark(size: 14).opacity(0.50).position(x: w * 0.44, y: h * 0.54)
                SakuraBlossomMark(size: 22).opacity(0.72).position(x: w * 0.76, y: h * 0.26)
                SakuraBlossomMark(size: 16).opacity(0.56).position(x: w * 0.90, y: h * 0.42)
                SakuraBlossomMark(size: 13).opacity(0.46).position(x: w * 0.68, y: h * 0.70)
                SakuraBlossomMark(size: 15).opacity(0.50).position(x: w * 0.14, y: h * 0.28)
                SakuraBlossomMark(size: 11).opacity(0.38).position(x: w * 0.24, y: h * 0.42)

                // Delicate drifting cherry blossom petals
                Ellipse()
                    .fill(AppTheme.sakuraPink.opacity(0.55))
                    .frame(width: 8, height: 4.5)
                    .rotationEffect(.degrees(-28))
                    .position(x: w * 0.60, y: h * 0.44)
                Ellipse()
                    .fill(AppTheme.sakuraPink.opacity(0.42))
                    .frame(width: 6.5, height: 3.8)
                    .rotationEffect(.degrees(22))
                    .position(x: w * 0.86, y: h * 0.66)
                Ellipse()
                    .fill(AppTheme.sakuraPink.opacity(0.40))
                    .frame(width: 6, height: 3.5)
                    .rotationEffect(.degrees(42))
                    .position(x: w * 0.32, y: h * 0.62)
            }
            .scaleEffect(x: flipped ? -1 : 1, y: 1)
        }
        .allowsHitTesting(false)
    }
}

/// Soft pastel Japanese sky, clouds, Mount Fuji silhouette, and Sakura branches behind top headers.
struct SakuraTopLandscape: View {
    var height: CGFloat = 215
    var opacity: Double = 0.55

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [
                    AppTheme.fujiBlue.opacity(0.26),
                    AppTheme.softBlush.opacity(0.28),
                    AppTheme.warmIvory.opacity(0.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: height)

            FujiAtmosphereView(placement: .topHeader, height: height, opacity: opacity)

            // Soft horizon clouds + readability mist on left where greeting sits
            ZStack {
                Capsule()
                    .fill(Color.white.opacity(0.34))
                    .frame(width: 140, height: 22)
                    .blur(radius: 6)
                    .offset(x: -75, y: -28)
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 110, height: 18)
                    .blur(radius: 5)
                    .offset(x: 65, y: -12)
            }
            .frame(height: height)

            SakuraBranchOverlay()
                .frame(height: min(height * 0.72, 150))

            LinearGradient(
                colors: [
                    AppTheme.warmIvory.opacity(0.42),
                    AppTheme.warmIvory.opacity(0.18),
                    AppTheme.warmIvory.opacity(0.0)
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

/// Recognizable Japanese Torii gate, snow-capped Mount Fuji, and Sakura mist footer artwork.
struct SakuraBottomLandscape: View {
    var height: CGFloat = 155

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                FujiAtmosphereView(placement: .bottomFooter, height: height, opacity: 0.30)

                // Warm sunrise/sunset gold & soft pink horizon glow
                RadialGradient(
                    colors: [
                        AppTheme.softGold.opacity(0.22),
                        AppTheme.sakuraPink.opacity(0.14),
                        AppTheme.warmIvory.opacity(0.0)
                    ],
                    center: .init(x: 0.56, y: 0.55),
                    startRadius: 8,
                    endRadius: w * 0.6
                )

                // Snow-capped Mount Fuji silhouette behind Torii gate
                Path { path in
                    path.move(to: CGPoint(x: w * 0.14, y: h))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.48, y: h * 0.24),
                        control: CGPoint(x: w * 0.34, y: h * 0.64)
                    )
                    path.addLine(to: CGPoint(x: w * 0.58, y: h * 0.24))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.94, y: h),
                        control: CGPoint(x: w * 0.72, y: h * 0.64)
                    )
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [AppTheme.fujiBlue.opacity(0.28), AppTheme.fujiBlue.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Fuji snow cap
                Path { path in
                    path.move(to: CGPoint(x: w * 0.43, y: h * 0.42))
                    path.addLine(to: CGPoint(x: w * 0.48, y: h * 0.24))
                    path.addLine(to: CGPoint(x: w * 0.58, y: h * 0.24))
                    path.addLine(to: CGPoint(x: w * 0.63, y: h * 0.43))
                    path.addLine(to: CGPoint(x: w * 0.57, y: h * 0.39))
                    path.addLine(to: CGPoint(x: w * 0.53, y: h * 0.45))
                    path.addLine(to: CGPoint(x: w * 0.49, y: h * 0.39))
                    path.closeSubpath()
                }
                .fill(Color.white.opacity(0.70))

                // Soft atmospheric hill & blossom wash
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h * 0.72))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.56, y: h * 0.66),
                        control: CGPoint(x: w * 0.30, y: h * 0.76)
                    )
                    path.addQuadCurve(
                        to: CGPoint(x: w, y: h * 0.56),
                        control: CGPoint(x: w * 0.82, y: h * 0.54)
                    )
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                }
                .fill(AppTheme.sakuraPink.opacity(0.14))

                // Traditional Vermilion Torii Gate anchored bottom-right
                ToriiGateMark()
                    .frame(width: 68, height: 64)
                    .opacity(0.36)
                    .position(x: w * 0.78, y: h - 34)

                // Framing cherry blossoms
                HStack {
                    HStack(spacing: 6) {
                        SakuraBlossomMark(size: 16).opacity(0.46)
                        SakuraBlossomMark(size: 11).opacity(0.34).offset(y: 6)
                    }
                    .padding(.leading, 18)
                    Spacer()
                    HStack(spacing: 5) {
                        SakuraBlossomMark(size: 10).opacity(0.32).offset(y: 4)
                        SakuraBlossomMark(size: 15).opacity(0.44)
                    }
                    .padding(.trailing, 20)
                }
                .padding(.bottom, 12)
            }
            .mask(
                LinearGradient(
                    colors: [.clear, .white.opacity(0.75), .white],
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
                // Kasagi top curved beam
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h * 0.16))
                    p.addQuadCurve(to: CGPoint(x: w, y: h * 0.16), control: CGPoint(x: w * 0.5, y: h * 0.24))
                    p.addLine(to: CGPoint(x: w * 0.94, y: h * 0.26))
                    p.addQuadCurve(to: CGPoint(x: w * 0.06, y: h * 0.26), control: CGPoint(x: w * 0.5, y: h * 0.30))
                    p.closeSubpath()
                }
                .fill(AppTheme.mutedVermilion)

                // Nuki crossbeam
                RoundedRectangle(cornerRadius: 2)
                    .fill(AppTheme.mutedVermilion)
                    .frame(width: w * 0.78, height: h * 0.08)
                    .position(x: w * 0.5, y: h * 0.42)

                // Gakuzuka center strut
                Rectangle()
                    .fill(AppTheme.mutedVermilion)
                    .frame(width: w * 0.09, height: h * 0.16)
                    .position(x: w * 0.5, y: h * 0.33)

                // Left & Right pillars
                RoundedRectangle(cornerRadius: 2)
                    .fill(AppTheme.mutedVermilion)
                    .frame(width: w * 0.11, height: h * 0.76)
                    .position(x: w * 0.27, y: h * 0.62)

                RoundedRectangle(cornerRadius: 2)
                    .fill(AppTheme.mutedVermilion)
                    .frame(width: w * 0.11, height: h * 0.76)
                    .position(x: w * 0.73, y: h * 0.62)
            }
        }
    }
}

/// Backward-compatible alias for secondary sheets while adopting the enhanced Sakura top landscape.
struct SakuraTopWatermark: View {
    var height: CGFloat = 155
    var opacity: Double = 0.42

    var body: some View {
        SakuraTopLandscape(height: height, opacity: opacity)
    }
}

/// Unified Japanese Sakura Edition screen wrapper used across all four primary tabs.
/// Renders top & bottom landscape artwork purely in the non-interactive background layer,
/// respecting native safe areas and ensuring the last item always scrolls above the tab bar.
struct SakuraScreenScaffold<Content: View>: View {
    var topHeight: CGFloat = 200
    var topOpacity: Double = 0.48
    var bottomHeight: CGFloat = 140
    let content: Content

    init(
        topHeight: CGFloat = 200,
        topOpacity: Double = 0.48,
        bottomHeight: CGFloat = 140,
        @ViewBuilder content: () -> Content
    ) {
        self.topHeight = topHeight
        self.topOpacity = topOpacity
        self.bottomHeight = bottomHeight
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

            content
        }
    }
}
