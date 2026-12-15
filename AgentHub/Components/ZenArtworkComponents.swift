import SwiftUI

/// Sumi-e brush Enso circle containing bold serif "A" and a pink sakura blossom (1:1 splash logo).
struct AgentHubEnsoLogo: View {
    var size: CGFloat = 112

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0.06, to: 0.96)
                .stroke(
                    AngularGradient(
                        colors: [
                            AppTheme.textPrimary.opacity(0.92),
                            AppTheme.textPrimary.opacity(0.62),
                            AppTheme.textPrimary.opacity(0.88)
                        ],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round)
                )
                .rotationEffect(.degrees(-25))
                .frame(width: size, height: size)

            Circle()
                .trim(from: 0.14, to: 0.82)
                .stroke(AppTheme.textPrimary.opacity(0.32), style: StrokeStyle(lineWidth: size * 0.024, lineCap: .round))
                .rotationEffect(.degrees(20))
                .frame(width: size * 0.86, height: size * 0.86)

            Text("A")
                .font(.system(size: size * 0.56, weight: .bold, design: .serif))
                .foregroundStyle(AppTheme.textPrimary)

            SakuraBlossomMark(size: size * 0.27)
                .offset(x: size * 0.34, y: size * 0.25)
        }
        .frame(width: size, height: size)
    }
}

struct SakuraPetalShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        // Authentic cherry blossom petal tapering at base with iconic V-cleft tip
        path.move(to: CGPoint(x: w * 0.50, y: h))
        path.addCurve(
            to: CGPoint(x: w * 0.08, y: h * 0.34),
            control1: CGPoint(x: w * 0.14, y: h * 0.78),
            control2: CGPoint(x: w * 0.04, y: h * 0.56)
        )
        path.addQuadCurve(
            to: CGPoint(x: w * 0.41, y: h * 0.02),
            control: CGPoint(x: w * 0.14, y: h * 0.05)
        )
        path.addLine(to: CGPoint(x: w * 0.50, y: h * 0.15))
        path.addLine(to: CGPoint(x: w * 0.59, y: h * 0.02))
        path.addQuadCurve(
            to: CGPoint(x: w * 0.92, y: h * 0.34),
            control: CGPoint(x: w * 0.86, y: h * 0.05)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.50, y: h),
            control1: CGPoint(x: w * 0.96, y: h * 0.56),
            control2: CGPoint(x: w * 0.86, y: h * 0.78)
        )
        path.closeSubpath()
        return path
    }
}

struct SakuraBlossomMark: View {
    var size: CGFloat = 24

    var body: some View {
        ZStack {
            ForEach(0..<5, id: \.self) { index in
                SakuraPetalShape()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.996, green: 0.835, blue: 0.875),
                                Color(red: 0.937, green: 0.616, blue: 0.690),
                                Color(red: 0.824, green: 0.357, blue: 0.490)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        SakuraPetalShape()
                            .stroke(Color.white.opacity(0.28), lineWidth: max(0.4, size * 0.015))
                    )
                    .frame(width: size * 0.42, height: size * 0.50)
                    .offset(y: -size * 0.25)
                    .rotationEffect(.degrees(Double(index) * 72))
            }

            // Delicate stamen rays
            ForEach(0..<8, id: \.self) { idx in
                Capsule()
                    .fill(Color(red: 0.98, green: 0.84, blue: 0.56).opacity(0.92))
                    .frame(width: max(0.8, size * 0.032), height: size * 0.14)
                    .offset(y: -size * 0.12)
                    .rotationEffect(.degrees(Double(idx) * 45 + 12))
            }

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 1.0, green: 0.94, blue: 0.72),
                            Color(red: 0.86, green: 0.42, blue: 0.52)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.12
                    )
                )
                .frame(width: size * 0.18, height: size * 0.18)
        }
        .frame(width: size, height: size)
    }
}

struct GitHubMarkBadge: View {
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            Circle()
                .fill(AppTheme.inkButton)
                .frame(width: size, height: size)
            // Minimalist GitHub-style silhouette in white
            VStack(spacing: 0) {
                HStack(spacing: size * 0.16) {
                    TriangleEar()
                        .fill(.white)
                        .frame(width: size * 0.14, height: size * 0.14)
                    TriangleEar()
                        .fill(.white)
                        .frame(width: size * 0.14, height: size * 0.14)
                        .scaleEffect(x: -1, y: 1)
                }
                .offset(y: size * 0.04)

                Ellipse()
                    .fill(.white)
                    .frame(width: size * 0.48, height: size * 0.36)

                RoundedRectangle(cornerRadius: size * 0.08)
                    .fill(.white)
                    .frame(width: size * 0.24, height: size * 0.18)
                    .offset(y: -size * 0.02)
            }
            .offset(y: size * 0.04)
        }
    }
}

private struct TriangleEar: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY * 0.6))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct GeminiBrandMark: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: size, height: size)
            Circle()
                .trim(from: 0.0, to: 0.28)
                .stroke(Color(red: 0.259, green: 0.522, blue: 0.957), style: StrokeStyle(lineWidth: size * 0.18, lineCap: .round))
            Circle()
                .trim(from: 0.28, to: 0.55)
                .stroke(Color(red: 0.204, green: 0.659, blue: 0.325), style: StrokeStyle(lineWidth: size * 0.18, lineCap: .round))
            Circle()
                .trim(from: 0.55, to: 0.78)
                .stroke(Color(red: 0.984, green: 0.737, blue: 0.020), style: StrokeStyle(lineWidth: size * 0.18, lineCap: .round))
            Circle()
                .trim(from: 0.78, to: 0.96)
                .stroke(Color(red: 0.918, green: 0.263, blue: 0.208), style: StrokeStyle(lineWidth: size * 0.18, lineCap: .round))
            Rectangle()
                .fill(Color(red: 0.259, green: 0.522, blue: 0.957))
                .frame(width: size * 0.36, height: size * 0.15)
                .offset(x: size * 0.16)
        }
        .frame(width: size * 0.85, height: size * 0.85)
    }
}

struct AntigravityBrandMark: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.22, green: 0.34, blue: 0.95), Color(red: 0.45, green: 0.28, blue: 0.92)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
            Image(systemName: "triangle.fill")
                .font(.system(size: size * 0.48, weight: .bold))
                .foregroundStyle(.white)
                .offset(y: -size * 0.02)
            Circle()
                .fill(Color(red: 0.98, green: 0.68, blue: 0.78))
                .frame(width: size * 0.18, height: size * 0.18)
                .offset(y: size * 0.12)
        }
    }
}

/// Primary deep charcoal pill CTA button (`New Task ✨`, `Send Task ✨`, `View Details →`, `View Full Changes →`).
struct InkPillButton: View {
    let title: String
    var trailingSymbol: String? = nil
    var trailingEmoji: String? = nil
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                if let trailingEmoji {
                    Text(trailingEmoji)
                        .font(.system(size: 15))
                } else if let trailingSymbol {
                    Image(systemName: trailingSymbol)
                        .font(.system(size: 14, weight: .semibold))
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                Capsule()
                    .fill(isDisabled ? AppTheme.textMuted : AppTheme.inkButton)
            )
            .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

/// Soft pill segmented control matching `Web Preview | Screenshot` and `Diff | Files (3)`.
struct SegmentedPillControl<Option: Hashable>: View {
    let options: [(title: String, value: Option)]
    @Binding var selection: Option

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.value) { item in
                let isSelected = selection == item.value
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selection = item.value
                    }
                } label: {
                    Text(item.title)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? AppTheme.textPrimary : AppTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            Capsule()
                                .fill(isSelected ? AppTheme.cardBackground : Color.clear)
                                .shadow(color: isSelected ? Color.black.opacity(0.10) : .clear, radius: 4, x: 0, y: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(AppTheme.subtleSurface, in: Capsule())
        .overlay(
            Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
        )
    }
}

/// Soft misty Fuji & Torii atmospheric backdrop for top headers or bottom footers.
struct FujiAtmosphereView: View {
    enum Placement {
        case topHeader
        case bottomFooter
    }

    let placement: Placement
    var height: CGFloat = 170
    var opacity: Double = 0.55

    var body: some View {
        Image("FujiAtmosphere")
            .resizable()
            .scaledToFill()
            .frame(height: height)
            .clipped()
            .opacity(opacity)
            .mask(
                LinearGradient(
                    colors: placement == .topHeader
                        ? [.white, .white.opacity(0.6), .clear]
                        : [.clear, .white.opacity(0.7), .white],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .allowsHitTesting(false)
    }
}

/// Cute coding robot avatar with sakura petal (`AgentRobotAvatar`).
struct RobotAvatarView: View {
    var size: CGFloat = 36

    var body: some View {
        Image("AgentRobotAvatar")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(
                Circle().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
            )
    }
}
