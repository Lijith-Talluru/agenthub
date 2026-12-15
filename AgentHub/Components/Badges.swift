import SwiftUI

struct StatusBadge: View {
    let status: TaskStatus
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: status.systemImage)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
            Text(compact ? status.displayTitle : status.rawValue)
                .font(.system(size: compact ? 11 : 11, weight: .semibold, design: compact ? .default : .monospaced))
        }
        .foregroundStyle(status.foregroundColor)
        .padding(.horizontal, compact ? 8 : 10)
        .padding(.vertical, compact ? 4 : 5)
        .background(status.backgroundColor, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(status.foregroundColor.opacity(0.24), lineWidth: 1)
        )
    }
}

struct ProviderBadge: View {
    let provider: CodingProviderKind
    var model: String? = nil

    private var tint: Color {
        switch provider {
        case .gemini: return AppTheme.accent
        case .antigravitySDK: return AppTheme.sakuraPink
        case .futureManagedAntigravity: return AppTheme.textMuted
        }
    }

    private var iconName: String {
        switch provider {
        case .gemini: return "sparkles"
        case .antigravitySDK: return "cpu"
        case .futureManagedAntigravity: return "cloud"
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: iconName)
                .font(.system(size: 11, weight: .semibold))
            Text(model.map { "\(provider.shortBadge) · \($0)" } ?? provider.shortBadge)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(provider == .antigravitySDK ? AppTheme.vermilionRed : tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(tint.opacity(0.12), in: Capsule())
    }
}
