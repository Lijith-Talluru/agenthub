import SwiftUI

/// Subtle traditional Japanese watermark header (Mount Fuji, Torii gate silhouette, and sakura blossoms)
/// anchored cleanly at the top of major screens.
struct SakuraTopWatermark: View {
    var height: CGFloat = 155
    var opacity: Double = 0.36

    var body: some View {
        ZStack(alignment: .topTrailing) {
            FujiAtmosphereView(placement: .topHeader, height: height, opacity: opacity)

            HStack(spacing: 8) {
                SakuraBlossomMark(size: 16)
                    .opacity(0.55)
                SakuraBlossomMark(size: 11)
                    .opacity(0.38)
                    .offset(y: 6)
            }
            .padding(.top, 10)
            .padding(.trailing, 18)
        }
        .allowsHitTesting(false)
    }
}

/// Consistent Japanese-inspired workspace footer bar respecting safe areas.
struct SakuraWorkspaceFooter: View {
    let workspaceName: String?
    let antigravityIdentity: String?
    let githubLogin: String?
    var onSwitchProfile: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image("AppMascotLogo")
                .resizable()
                .scaledToFill()
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(AppTheme.subtleGold.opacity(0.6), lineWidth: 0.8)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(workspaceName ?? "No Workspace Selected")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(antigravityIdentity ?? "Antigravity disconnected")
                        .foregroundStyle(antigravityIdentity != nil ? AppTheme.warmBrown : AppTheme.mutedVermilion)
                    Text("·")
                        .foregroundStyle(AppTheme.textMuted)
                    Text(githubLogin.map { "@\($0)" } ?? "GitHub disconnected")
                        .foregroundStyle(githubLogin != nil ? AppTheme.textSecondary : AppTheme.mutedVermilion)
                }
                .font(.caption2)
                .lineLimit(1)
            }

            Spacer(minLength: 6)

            if let onSwitchProfile {
                Button(action: onSwitchProfile) {
                    HStack(spacing: 4) {
                        SakuraBlossomMark(size: 11)
                        Text("Switch")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AppTheme.softBlush, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .background(AppTheme.warmIvory.opacity(0.85))
        .overlay(alignment: .top) {
            Divider().overlay(AppTheme.subtleGold.opacity(0.35))
        }
    }
}
