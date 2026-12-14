import SwiftUI

struct TaskSummaryRowView: View {
    let task: AgentTask

    private var iconName: String {
        switch task.status {
        case .completed, .prCreated, .approved:
            return task.status == .prCreated ? "star.fill" : "checkmark"
        case .failed, .cancelled:
            return "xmark"
        case .reviewRequired:
            return "eye.fill"
        default:
            return "play.fill"
        }
    }

    private var iconTint: Color {
        switch task.status {
        case .completed, .approved:
            return AppTheme.success
        case .prCreated:
            return AppTheme.purple
        case .failed, .cancelled:
            return AppTheme.danger
        case .reviewRequired:
            return AppTheme.warning
        default:
            return AppTheme.accent
        }
    }

    var body: some View {
        SectionCard(padding: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(iconTint)
                        .frame(width: 32, height: 32)
                    Image(systemName: iconName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(task.updatedAt, style: .relative)
                        Text("·")
                        Text(task.repositoryName)
                            .lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                }

                Spacer(minLength: 4)

                if task.hasReadyPreview {
                    Image("PreviewHeroArt")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
                        )
                } else {
                    GitHubMarkBadge(size: 32)
                }
            }
        }
    }
}
