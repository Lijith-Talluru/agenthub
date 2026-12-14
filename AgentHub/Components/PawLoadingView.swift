import SwiftUI

/// Native vector Golden Retriever paw silhouette rendered as an SVG-equivalent clipping mask.
struct PawSilhouetteShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height

        // Four toe beans positioned ergonomically above the main metacarpal pad
        let toes: [(x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat, rot: Double)] = [
            (0.20, 0.38, 0.095, 0.125, -18),
            (0.39, 0.22, 0.095, 0.135, -6),
            (0.61, 0.22, 0.095, 0.135, 6),
            (0.80, 0.38, 0.095, 0.125, 18),
        ]

        for toe in toes {
            let ellipseRect = CGRect(
                x: (toe.x - toe.rx) * w,
                y: (toe.y - toe.ry) * h,
                width: toe.rx * 2 * w,
                height: toe.ry * 2 * h
            )
            let center = CGPoint(x: ellipseRect.midX, y: ellipseRect.midY)
            var toePath = Path(ellipseIn: ellipseRect)
            let transform = CGAffineTransform(translationX: center.x, y: center.y)
                .rotated(by: CGFloat(toe.rot * .pi / 180))
                .translatedBy(x: -center.x, y: -center.y)
            toePath = toePath.applying(transform)
            path.addPath(toePath)
        }

        // Main palm pad with soft tri-lobe bottom silhouette
        var pad = Path()
        pad.move(to: CGPoint(x: 0.50 * w, y: 0.44 * h))
        pad.addCurve(
            to: CGPoint(x: 0.78 * w, y: 0.68 * h),
            control1: CGPoint(x: 0.68 * w, y: 0.44 * h),
            control2: CGPoint(x: 0.79 * w, y: 0.54 * h)
        )
        pad.addCurve(
            to: CGPoint(x: 0.65 * w, y: 0.87 * h),
            control1: CGPoint(x: 0.77 * w, y: 0.80 * h),
            control2: CGPoint(x: 0.72 * w, y: 0.87 * h)
        )
        pad.addCurve(
            to: CGPoint(x: 0.50 * w, y: 0.82 * h),
            control1: CGPoint(x: 0.58 * w, y: 0.87 * h),
            control2: CGPoint(x: 0.54 * w, y: 0.82 * h)
        )
        pad.addCurve(
            to: CGPoint(x: 0.35 * w, y: 0.87 * h),
            control1: CGPoint(x: 0.46 * w, y: 0.82 * h),
            control2: CGPoint(x: 0.42 * w, y: 0.87 * h)
        )
        pad.addCurve(
            to: CGPoint(x: 0.22 * w, y: 0.68 * h),
            control1: CGPoint(x: 0.28 * w, y: 0.87 * h),
            control2: CGPoint(x: 0.23 * w, y: 0.80 * h)
        )
        pad.addCurve(
            to: CGPoint(x: 0.50 * w, y: 0.44 * h),
            control1: CGPoint(x: 0.21 * w, y: 0.54 * h),
            control2: CGPoint(x: 0.32 * w, y: 0.44 * h)
        )
        pad.closeSubpath()
        path.addPath(pad)
        return path
    }
}

/// Reusable animated SVG-style paw loader: white silhouette filling bottom-to-top with warm brown
/// and emitting a subtle gold glow on completion, respecting Reduce Motion.
struct PawLoadingView: View {
    var size: CGFloat = 54
    var message: String? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fillFraction: CGFloat = 0.08
    @State private var glowIntensity: Double = 0.0

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                PawSilhouetteShape()
                    .fill(AppTheme.softWhite)
                    .overlay(
                        PawSilhouetteShape()
                            .stroke(AppTheme.hairlineBorder, lineWidth: 1.5)
                    )
                    .shadow(
                        color: AppTheme.subtleGold.opacity(reduceMotion ? 0.35 : glowIntensity * 0.65),
                        radius: reduceMotion ? 8 : 12
                    )

                GeometryReader { geo in
                    let effectiveFill = reduceMotion ? 0.72 : fillFraction
                    VStack(spacing: 0) {
                        Color.clear
                            .frame(height: max(0, geo.size.height * (1 - effectiveFill)))
                        LinearGradient(
                            colors: [AppTheme.subtleGold.opacity(0.9), AppTheme.warmBrown],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: geo.size.height * effectiveFill)
                    }
                }
                .mask(PawSilhouetteShape())
            }
            .frame(width: size, height: size)

            if let message, !message.isEmpty {
                Text(message)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .accessibilityLabel(message ?? "Loading")
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                fillFraction = 0.0
                glowIntensity = 0.0
                withAnimation(.easeInOut(duration: 1.35)) {
                    fillFraction = 1.0
                }
                try? await Task.sleep(for: .milliseconds(1150))
                if Task.isCancelled { break }
                withAnimation(.easeOut(duration: 0.35)) {
                    glowIntensity = 1.0
                }
                try? await Task.sleep(for: .milliseconds(450))
                if Task.isCancelled { break }
                withAnimation(.easeIn(duration: 0.25)) {
                    glowIntensity = 0.0
                    fillFraction = 0.0
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
}

/// Golden Retriever Mascot + Sakura Empty State view shown when genuine backend data has 0 items.
struct SakuraEmptyStateView: View {
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        SectionCard(padding: 22) {
            VStack(spacing: 14) {
                ZStack(alignment: .topTrailing) {
                    Image("AppMascotLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 78, height: 78)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(AppTheme.subtleGold.opacity(0.55), lineWidth: 1.2)
                        )
                        .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 4)

                    SakuraBlossomMark(size: 20)
                        .offset(x: 6, y: -6)
                }

                Text(title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.center)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)

                if let actionTitle, let action {
                    InkPillButton(title: actionTitle, trailingSymbol: "plus.circle.fill", action: action)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}
