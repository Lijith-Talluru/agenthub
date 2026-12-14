import SwiftUI

// MARK: - Shared Sakura Widget Surface

struct SakuraWidgetShell<Content: View>: View {
    enum SizeClass {
        case small
        case medium
        case large

        var height: CGFloat {
            switch self {
            case .small: return 168
            case .medium: return 168
            case .large: return 348
            }
        }
    }

    let sizeClass: SizeClass
    let content: Content

    init(sizeClass: SizeClass, @ViewBuilder content: () -> Content) {
        self.sizeClass = sizeClass
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [AppTheme.softWhite, AppTheme.warmIvory],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            SakuraBlossomMark(size: 32)
                .opacity(0.18)
                .padding(10)

            content
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(height: sizeClass.height)
        .frame(maxWidth: sizeClass == .small ? 174 : .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 4)
    }
}

// MARK: - Widget 1: Agent Status (Small)

struct AgentStatusSmallWidgetView: View {
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        SakuraWidgetShell(sizeClass: .small) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    AgentHubEnsoLogo(size: 28)
                    Spacer()
                    Circle()
                        .fill(snapshot.agentStatus.activeAgentsCount > 0 ? AppTheme.sakuraSuccess : AppTheme.fujiBlue)
                        .frame(width: 9, height: 9)
                }

                Spacer(minLength: 2)

                Text(snapshot.agentStatus.currentHeadline)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppTheme.inkBlack)
                    .lineLimit(2)

                Text("\(snapshot.agentStatus.availableProvidersCount) providers ready")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)

                Text(snapshot.agentStatus.activeProviderName ?? "All agents idle")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)
                    .lineLimit(1)
            }
        }
    }
}

// MARK: - Widget 2: Task Overview (Small)

struct TaskOverviewSmallWidgetView: View {
    let snapshot: AgentHubWidgetSnapshot

    private var total: Int {
        max(1, snapshot.taskSummary.activeCount + snapshot.taskSummary.completedTodayCount + snapshot.taskSummary.failedCount)
    }

    var body: some View {
        SakuraWidgetShell(sizeClass: .small) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Tasks")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    Text("\(snapshot.taskSummary.completedTodayCount) done")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.sakuraSuccess)
                }

                HStack(spacing: 8) {
                    miniStat(value: snapshot.taskSummary.activeCount, label: "Active", tint: AppTheme.fujiBlue)
                    miniStat(value: snapshot.taskSummary.completedTodayCount, label: "Done", tint: AppTheme.sakuraSuccess)
                    miniStat(value: snapshot.taskSummary.failedCount, label: "Fail", tint: AppTheme.mutedVermilion)
                }

                Spacer(minLength: 2)

                GeometryReader { geo in
                    let ratio = CGFloat(snapshot.taskSummary.completedTodayCount) / CGFloat(total)
                    ZStack(alignment: .leading) {
                        Capsule().fill(AppTheme.softBlush)
                        Capsule()
                            .fill(AppTheme.sakuraSuccess)
                            .frame(width: max(8, geo.size.width * ratio))
                    }
                }
                .frame(height: 6)
            }
        }
    }

    private func miniStat(value: Int, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(value)")
                .font(.title3.weight(.bold))
                .foregroundStyle(AppTheme.inkBlack)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Widget 3: Pending Approvals (Small)

struct PendingApprovalsSmallWidgetView: View {
    let snapshot: AgentHubWidgetSnapshot
    var onReviewTap: ((UUID) -> Void)? = nil

    var body: some View {
        SakuraWidgetShell(sizeClass: .small) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Approvals")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    Text("\(snapshot.taskSummary.pendingApprovalsCount)")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(AppTheme.softBlush, in: Capsule())
                        .foregroundStyle(AppTheme.mutedVermilion)
                }

                if let first = snapshot.pendingApprovals.first {
                    Text(first.projectName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.mutedVermilion)
                    Text(first.taskTitle)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button {
                        onReviewTap?(first.id)
                    } label: {
                        Text("Review Now →")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AppTheme.inkBlack, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Spacer()
                    Text("All caught up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                }
            }
        }
    }
}

// MARK: - Widget 4: AI Usage (Small)

struct AIUsageSmallWidgetView: View {
    let usage: AIProviderUsage

    var body: some View {
        SakuraWidgetShell(sizeClass: .small) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    GeminiBrandMark(size: 20)
                    Text(usage.providerDisplayName)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                }

                Spacer(minLength: 2)

                if let pct = usage.verifiedPercentage, usage.healthState != .unavailable {
                    Text("\(pct)%")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(pct >= 90 ? AppTheme.mutedVermilion : AppTheme.inkBlack)
                    Text(usage.remainingQuotaDescription)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                } else {
                    Text("Usage unavailable")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textSecondary)
                    Text("No verified provider telemetry")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }

                Text(usage.healthState.rawValue)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(usage.healthState == .healthy ? AppTheme.sakuraSuccess : AppTheme.sakuraAmber)
            }
        }
    }
}

// MARK: - Widget 5: AI Provider Overview (Medium)

struct AIProviderOverviewMediumWidgetView: View {
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        SakuraWidgetShell(sizeClass: .medium) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("AI Providers")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    Text(snapshot.cacheState.rawValue)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(AppTheme.textMuted)
                }

                HStack(spacing: 10) {
                    providerTile(usage: snapshot.geminiUsage, isGemini: true)
                    providerTile(usage: snapshot.antigravityUsage, isGemini: false)
                }
            }
        }
    }

    private func providerTile(usage: AIProviderUsage, isGemini: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if isGemini {
                    GeminiBrandMark(size: 18)
                } else {
                    AntigravityBrandMark(size: 18)
                }
                Text(usage.providerDisplayName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(AppTheme.inkBlack)
            }

            if let pct = usage.verifiedPercentage, usage.healthState != .unavailable {
                Text("\(pct)% used")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(AppTheme.inkBlack)
                Text(usage.remainingQuotaDescription)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            } else {
                Text("Usage unavailable")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                Text(usage.rateLimitStatus)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textMuted)
                    .lineLimit(1)
            }

            Text(usage.healthState.rawValue)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(usage.healthState == .healthy ? AppTheme.sakuraSuccess : AppTheme.sakuraAmber)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.warmIvory, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
        )
    }
}

// MARK: - Widget 6: Task Summary (Medium)

struct TaskSummaryMediumWidgetView: View {
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        SakuraWidgetShell(sizeClass: .medium) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    AgentHubEnsoLogo(size: 22)
                    Text("SparkFlow Tasks")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    Text("\(snapshot.taskSummary.pendingApprovalsCount) review")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.mutedVermilion)
                }

                HStack(spacing: 10) {
                    statChip(value: snapshot.taskSummary.activeCount, label: "Active", bg: AppTheme.fujiBlue.opacity(0.22))
                    statChip(value: snapshot.taskSummary.totalCompletedCount, label: "Completed", bg: AppTheme.sakuraSuccess.opacity(0.22))
                    statChip(value: snapshot.taskSummary.failedCount, label: "Failed", bg: AppTheme.softBlush)
                }

                if let proj = snapshot.taskSummary.latestProjectName, let headline = snapshot.taskSummary.latestHeadline {
                    Text("\(proj): \(headline)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                } else {
                    Text("No recent project activity")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textMuted)
                }
            }
        }
    }

    private func statChip(value: Int, label: String, bg: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.title3.weight(.bold))
                .foregroundStyle(AppTheme.inkBlack)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Widget 7: Quick Approval (Medium)

struct QuickApprovalMediumWidgetView: View {
    let snapshot: AgentHubWidgetSnapshot
    var onAcceptConfirm: ((TaskApprovalSnapshot) -> Void)? = nil
    var onRejectConfirm: ((TaskApprovalSnapshot) -> Void)? = nil

    var body: some View {
        SakuraWidgetShell(sizeClass: .medium) {
            if let item = snapshot.pendingApprovals.first {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(item.projectName)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.mutedVermilion)
                        Spacer()
                        Text("Task #\(item.displayNumber)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textMuted)
                    }

                    Text(item.taskTitle)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                        .lineLimit(1)

                    Text("\(item.testSummaryText) · \(item.hasReadyPreview ? "Preview Ready" : "No preview")")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    HStack(spacing: 8) {
                        Button {
                            onRejectConfirm?(item)
                        } label: {
                            Text("Reject")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(AppTheme.softBlush, in: Capsule())
                                .foregroundStyle(AppTheme.mutedVermilion)
                        }
                        .buttonStyle(.plain)

                        Button {
                            onAcceptConfirm?(item)
                        } label: {
                            Text("Accept (Confirm)")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(AppTheme.inkBlack, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Quick Approval")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    Text("No tasks currently awaiting approval.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                }
            }
        }
    }
}

// MARK: - Widget 8: Project Activity (Large)

struct ProjectActivityLargeWidgetView: View {
    let snapshot: AgentHubWidgetSnapshot
    var onSelectTask: ((UUID) -> Void)? = nil

    var body: some View {
        SakuraWidgetShell(sizeClass: .large) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    AgentHubEnsoLogo(size: 24)
                    Text("Project Activity")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    Text("\(snapshot.taskSummary.activeCount) active")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.fujiBlue)
                }

                if snapshot.recentActivity.isEmpty {
                    Spacer()
                    Text("No coding tasks yet. Tap New Task in SparkFlow to get started.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                } else {
                    ForEach(snapshot.recentActivity.prefix(4)) { item in
                        Button {
                            onSelectTask?(item.taskID)
                        } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(item.status.foregroundColor)
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(AppTheme.inkBlack)
                                        .lineLimit(1)
                                    Text("\(item.projectName) · \(item.status.displayTitle)")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if item.hasPreview {
                                    Text("Preview")
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(AppTheme.sakuraSuccess.opacity(0.22), in: Capsule())
                                        .foregroundStyle(AppTheme.inkBlack)
                                }
                            }
                            .padding(10)
                            .background(AppTheme.warmIvory, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Widget 9: AI Usage Overview (Large)

struct AIUsageOverviewLargeWidgetView: View {
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        SakuraWidgetShell(sizeClass: .large) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("AI Usage & Budget")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    Text("Est. $\(String(format: "%.2f", snapshot.budget.estimatedSpendUSD)) / $\(String(format: "%.0f", snapshot.budget.monthlyLimitUSD))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.mutedVermilion)
                }

                HStack(spacing: 10) {
                    AIUsageSmallWidgetSummaryTile(usage: snapshot.geminiUsage)
                    AIUsageSmallWidgetSummaryTile(usage: snapshot.antigravityUsage)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("7-Day Gemini Token History")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.textSecondary)

                    if snapshot.geminiUsage.historicalDailyTokens.isEmpty {
                        Text("Usage unavailable")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textMuted)
                    } else {
                        let maxVal = max(1, snapshot.geminiUsage.historicalDailyTokens.max() ?? 1)
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(Array(snapshot.geminiUsage.historicalDailyTokens.enumerated()), id: \.offset) { _, val in
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(AppTheme.sakuraPink)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: max(10, CGFloat(val) / CGFloat(maxVal) * 46))
                            }
                        }
                        .frame(height: 50)
                    }
                }
                .padding(10)
                .background(AppTheme.warmIvory, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack {
                    Text("Remaining Budget: $\(String(format: "%.2f", snapshot.budget.remainingBudgetUSD))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.textSecondary)
                    Spacer()
                    if let reset = snapshot.geminiUsage.resetTime {
                        Text("Resets \(reset, style: .relative)")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }
            }
        }
    }
}

private struct AIUsageSmallWidgetSummaryTile: View {
    let usage: AIProviderUsage

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(usage.providerDisplayName)
                .font(.caption.weight(.bold))
                .foregroundStyle(AppTheme.inkBlack)
            if let pct = usage.verifiedPercentage {
                Text("\(pct)% quota")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.inkBlack)
            } else {
                Text("Usage unavailable")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Text(usage.rateLimitStatus)
                .font(.caption2)
                .foregroundStyle(AppTheme.textMuted)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.warmIvory, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
