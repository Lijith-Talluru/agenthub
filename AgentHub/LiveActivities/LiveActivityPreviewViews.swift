import SwiftUI

struct LiveActivityPreviewCard: View {
    let activity: LiveTaskActivitySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. Lock Screen Live Activity Banner (Sakura Edition)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 8) {
                        AgentHubEnsoLogo(size: 24)
                        Text("AgentHub")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.inkBlack)
                        Text("· \(activity.projectName)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer()
                    Text(activity.startedAt, style: .timer)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(AppTheme.mutedVermilion)
                }

                Text(activity.taskTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.inkBlack)

                HStack(spacing: 8) {
                    Image(systemName: activity.stage.systemImage)
                        .foregroundStyle(AppTheme.mutedVermilion)
                    Text(activity.stage.rawValue)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    if let eta = activity.estimatedRemainingSeconds {
                        Text("~\(Int(eta / 60))m left")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                Text(activity.latestUpdate)
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(2)

                // Stage milestone pips (honest stages, no fabricated % progress)
                HStack(spacing: 4) {
                    ForEach(LiveActivityStage.allCases.prefix(8), id: \.id) { stage in
                        let idx = LiveActivityStage.allCases.firstIndex(of: stage) ?? 0
                        let curIdx = LiveActivityStage.allCases.firstIndex(of: activity.stage) ?? 0
                        Capsule()
                            .fill(idx <= curIdx ? AppTheme.sakuraPink : AppTheme.softBlush)
                            .frame(height: 4)
                    }
                }
            }
            .padding(16)
            .background(AppTheme.warmIvory, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(AppTheme.sakuraPink.opacity(0.6), lineWidth: 1.2)
            )
            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 4)

            // 2. Dynamic Island Presentations (Compact, Minimal, Expanded)
            Text("Dynamic Island Presentations (Phase 1 Design Preview)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.textSecondary)

            HStack(spacing: 12) {
                // Compact pill
                HStack(spacing: 8) {
                    SakuraBlossomMark(size: 16)
                    Text("#\(activity.displayNumber)")
                        .font(.caption2.monospaced().weight(.bold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 10)
                    Image(systemName: activity.stage.systemImage)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.sakuraPink)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.black, in: Capsule())

                // Minimal circle
                ZStack {
                    Circle().fill(Color.black).frame(width: 34, height: 34)
                    SakuraBlossomMark(size: 16)
                }
            }

            // Expanded Dynamic Island
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    HStack(spacing: 6) {
                        SakuraBlossomMark(size: 18)
                        Text(activity.projectName)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text(activity.startedAt, style: .timer)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(AppTheme.sakuraPink)
                }
                Text(activity.stage.rawValue)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                Text(activity.latestUpdate)
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.75))
                    .lineLimit(1)
            }
            .padding(14)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}
