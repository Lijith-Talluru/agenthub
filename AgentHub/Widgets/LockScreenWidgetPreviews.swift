import SwiftUI

struct LockScreenWidgetPreviewGrid: View {
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Lock Screen Accessory Widgets (Sakura Minimalist)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(AppTheme.inkBlack)

            // Simulated frosted iOS Lock Screen surface
            VStack(alignment: .leading, spacing: 14) {
                // Accessory Inline
                HStack(spacing: 6) {
                    Image(systemName: "bell.badge.fill")
                    Text("\(snapshot.taskSummary.pendingApprovalsCount) Approval\(snapshot.taskSummary.pendingApprovalsCount == 1 ? "" : "s") Pending")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.18), in: Capsule())

                HStack(spacing: 14) {
                    // Accessory Circular: Agent availability
                    VStack(spacing: 2) {
                        Text("\(snapshot.agentStatus.activeAgentsCount)")
                            .font(.title3.weight(.bold))
                        Text("ACTIVE")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 62, height: 62)
                    .background(Color.white.opacity(0.16), in: Circle())
                    .overlay(Circle().strokeBorder(AppTheme.sakuraPink, lineWidth: 3))

                    // Accessory Rectangular: Active task status
                    VStack(alignment: .leading, spacing: 3) {
                        Label("\(snapshot.agentStatus.activeAgentsCount) Agents Active", systemImage: "sparkles")
                            .font(.caption.weight(.bold))
                        Text(snapshot.taskSummary.latestHeadline ?? "No active tasks")
                            .font(.caption2)
                            .lineLimit(1)
                        Text(snapshot.taskSummary.latestProjectName ?? "SparkFlow")
                            .font(.caption2)
                            .opacity(0.8)
                    }
                    .foregroundStyle(.white)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    // Compact AI Usage Accessory Circular
                    VStack(spacing: 2) {
                        if let pct = snapshot.geminiUsage.verifiedPercentage {
                            Text("\(pct)%")
                                .font(.subheadline.weight(.bold))
                            Text("GEMINI")
                                .font(.system(size: 7, weight: .bold))
                        } else {
                            Text("--")
                                .font(.subheadline.weight(.bold))
                            Text("N/A")
                                .font(.system(size: 7, weight: .bold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 62, height: 62)
                    .background(Color.white.opacity(0.16), in: Circle())
                    .overlay(Circle().strokeBorder(AppTheme.fujiBlue, lineWidth: 3))
                }

                // Inline compact AI usage example
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                    if let pct = snapshot.geminiUsage.verifiedPercentage {
                        Text("Gemini Usage \(pct)%")
                    } else {
                        Text("Gemini Usage unavailable")
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.92))
            }
            .padding(16)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.19, green: 0.22, blue: 0.29), Color(red: 0.28, green: 0.25, blue: 0.30)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 22, style: .continuous)
            )
        }
    }
}
