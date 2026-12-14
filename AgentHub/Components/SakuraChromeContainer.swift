import SwiftUI

/// Subtle Japanese Sakura branch & blossom vector ornament used on top/bottom landscapes.
struct SakuraBranchOverlay: View {
    var flipped: Bool = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: w * 0.42, y: 0))
                    path.addQuadCurve(
                        to: CGPoint(x: w, y: h * 0.46),
                        control: CGPoint(x: w * 0.72, y: h * 0.34)
                    )
                    path.move(to: CGPoint(x: w * 0.68, y: h * 0.25))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.50, y: h * 0.56),
                        control: CGPoint(x: w * 0.60, y: h * 0.40)
                    )
                    path.move(to: CGPoint(x: w * 0.84, y: h * 0.36))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.70, y: h * 0.72),
                        control: CGPoint(x: w * 0.79, y: h * 0.54)
                    )
                }
                .stroke(
                    AppTheme.warmBrown.opacity(0.24),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                )

                // Blossom clusters along branch curves
                SakuraBlossomMark(size: 18)
                    .opacity(0.60)
                    .position(x: w * 0.56, y: h * 0.14)
                SakuraBlossomMark(size: 13)
                    .opacity(0.45)
                    .position(x: w * 0.50, y: h * 0.54)
                SakuraBlossomMark(size: 20)
                    .opacity(0.65)
                    .position(x: w * 0.78, y: h * 0.28)
                SakuraBlossomMark(size: 14)
                    .opacity(0.50)
                    .position(x: w * 0.90, y: h * 0.44)
                SakuraBlossomMark(size: 11)
                    .opacity(0.42)
                    .position(x: w * 0.70, y: h * 0.70)

                // Gentle falling petals
                Ellipse()
                    .fill(AppTheme.sakuraPink.opacity(0.48))
                    .frame(width: 7, height: 4)
                    .rotationEffect(.degrees(-28))
                    .position(x: w * 0.62, y: h * 0.42)
                Ellipse()
                    .fill(AppTheme.sakuraPink.opacity(0.36))
                    .frame(width: 6, height: 3.5)
                    .rotationEffect(.degrees(22))
                    .position(x: w * 0.86, y: h * 0.66)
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

/// Subtle Japanese distant mountains & Sakura horizon anchored seamlessly at the bottom background.
struct SakuraBottomLandscape: View {
    var height: CGFloat = 155

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .bottom) {
                FujiAtmosphereView(placement: .bottomFooter, height: height, opacity: 0.24)

                // Distant gentle mountain ridge
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h * 0.64))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.44, y: h * 0.44),
                        control: CGPoint(x: w * 0.24, y: h * 0.40)
                    )
                    path.addQuadCurve(
                        to: CGPoint(x: w, y: h * 0.56),
                        control: CGPoint(x: w * 0.74, y: h * 0.62)
                    )
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                }
                .fill(AppTheme.fujiBlue.opacity(0.13))

                // Soft sakura hill foreground wash
                Path { path in
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: 0, y: h * 0.74))
                    path.addQuadCurve(
                        to: CGPoint(x: w * 0.56, y: h * 0.66),
                        control: CGPoint(x: w * 0.30, y: h * 0.78)
                    )
                    path.addQuadCurve(
                        to: CGPoint(x: w, y: h * 0.54),
                        control: CGPoint(x: w * 0.82, y: h * 0.52)
                    )
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                }
                .fill(AppTheme.sakuraPink.opacity(0.12))

                // Subtle left & right cherry blossom accents
                HStack {
                    HStack(spacing: 6) {
                        SakuraBlossomMark(size: 16).opacity(0.45)
                        SakuraBlossomMark(size: 11).opacity(0.32).offset(y: 6)
                    }
                    .padding(.leading, 18)
                    Spacer()
                    HStack(spacing: 5) {
                        SakuraBlossomMark(size: 10).opacity(0.30).offset(y: 4)
                        SakuraBlossomMark(size: 15).opacity(0.42)
                    }
                    .padding(.trailing, 20)
                }
                .padding(.bottom, 12)
            }
            .mask(
                LinearGradient(
                    colors: [.clear, .white.opacity(0.65), .white],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .frame(height: height)
        .allowsHitTesting(false)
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
