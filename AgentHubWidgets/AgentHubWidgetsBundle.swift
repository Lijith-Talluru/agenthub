import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Widget Timeline Provider (App Group Snapshot)

struct AgentHubTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: AgentHubWidgetSnapshot
}

struct AgentHubSnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> AgentHubTimelineEntry {
        AgentHubTimelineEntry(date: Date(), snapshot: Self.placeholderSnapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (AgentHubTimelineEntry) -> Void) {
        let loaded = AppGroupSnapshotStore.load() ?? Self.placeholderSnapshot()
        completion(AgentHubTimelineEntry(date: Date(), snapshot: loaded))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AgentHubTimelineEntry>) -> Void) {
        let now = Date()
        let loaded = AppGroupSnapshotStore.load() ?? Self.placeholderSnapshot()
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        let entry = AgentHubTimelineEntry(date: now, snapshot: loaded)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    static func placeholderSnapshot() -> AgentHubWidgetSnapshot {
        let now = Date()
        return AgentHubWidgetSnapshot(
            generatedAt: now,
            cacheState: .empty,
            agentStatus: AgentStatusSnapshot(
                activeAgentsCount: 0,
                availableProvidersCount: 2,
                currentHeadline: "Open AgentHub to sync",
                activeProviderName: "Antigravity",
                updatedAt: now
            ),
            taskSummary: TaskSummarySnapshot(
                activeCount: 0,
                completedTodayCount: 0,
                totalCompletedCount: 0,
                failedCount: 0,
                pendingApprovalsCount: 0,
                latestProjectName: nil,
                latestHeadline: nil
            ),
            pendingApprovals: [],
            geminiUsage: AIProviderUsage(
                providerKind: .gemini,
                providerDisplayName: "Gemini",
                apiTokensUsed: nil,
                apiTokensLimit: nil,
                apiRequestsUsed: nil,
                apiRequestsLimit: nil,
                subscriptionUsagePercent: nil,
                rateLimitStatus: "Usage unavailable",
                resetTime: nil,
                estimatedCostUSD: nil,
                actualBilledCostUSD: nil,
                healthState: .unavailable,
                historicalDailyTokens: [],
                updatedAt: now
            ),
            antigravityUsage: AIProviderUsage(
                providerKind: .antigravitySDK,
                providerDisplayName: "Antigravity",
                apiTokensUsed: nil,
                apiTokensLimit: nil,
                apiRequestsUsed: nil,
                apiRequestsLimit: nil,
                subscriptionUsagePercent: nil,
                rateLimitStatus: "Usage unavailable",
                resetTime: nil,
                estimatedCostUSD: nil,
                actualBilledCostUSD: nil,
                healthState: .unavailable,
                historicalDailyTokens: [],
                updatedAt: now
            ),
            providerStatuses: [],
            budget: BudgetSummary(
                monthlyLimitUSD: 25,
                estimatedSpendUSD: 0,
                actualBilledSpendUSD: nil,
                warningThresholds: [50, 80, 90, 100],
                stopNewTasksWhenReached: true,
                autoFallbackEnabled: false
            ),
            recentActivity: []
        )
    }
}

// MARK: - Authenticated App Intent (Opens App for Secure Confirmation)

struct ReviewTaskInAppIntent: AppIntent {
    static var title: LocalizedStringResource = "Review Task Approval"
    static var description = IntentDescription("Opens AgentHub to authenticate and confirm code approval or change requests.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Task ID")
    var taskID: String

    @Parameter(title: "Decision")
    var decision: String

    init() {
        self.taskID = ""
        self.decision = "review"
    }

    init(taskID: String, decision: String) {
        self.taskID = taskID
        self.decision = decision
    }

    func perform() async throws -> some IntentResult {
        return .result()
    }
}

// MARK: - Widgets

struct AgentHubStatusWidget: Widget {
    let kind = "AgentHubStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AgentHubSnapshotProvider()) { entry in
            AgentStatusWidgetEntryView(snapshot: entry.snapshot)
                .containerBackground(AppTheme.warmIvory, for: .widget)
        }
        .configurationDisplayName("Agent Status")
        .description("Live active agent count and provider readiness.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

private struct AgentStatusWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 1) {
                Text("\(snapshot.agentStatus.activeAgentsCount)")
                    .font(.title3.weight(.bold))
                Text("ACTIVE")
                    .font(.system(size: 8, weight: .bold))
            }
            .widgetURL(URL(string: "agenthub://live-tasks"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("\(snapshot.agentStatus.activeAgentsCount) Agents Active", systemImage: "sparkles")
                    .font(.caption.weight(.bold))
                Text(snapshot.taskSummary.latestHeadline ?? "No active coding tasks")
                    .font(.caption2)
                    .lineLimit(1)
                Text(snapshot.taskSummary.latestProjectName ?? "AgentHub")
                    .font(.caption2)
                    .opacity(0.8)
            }
            .widgetURL(URL(string: "agenthub://live-tasks"))
        default:
            AgentStatusSmallWidgetView(snapshot: snapshot)
                .widgetURL(URL(string: "agenthub://live-tasks"))
        }
    }
}

struct AgentHubTaskSummaryWidget: Widget {
    let kind = "AgentHubTaskSummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AgentHubSnapshotProvider()) { entry in
            TaskSummaryWidgetEntryView(snapshot: entry.snapshot)
                .containerBackground(AppTheme.warmIvory, for: .widget)
        }
        .configurationDisplayName("Task Overview")
        .description("Active, completed, and failed remote coding tasks.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct TaskSummaryWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        Group {
            if family == .systemMedium {
                TaskSummaryMediumWidgetView(snapshot: snapshot)
            } else {
                TaskOverviewSmallWidgetView(snapshot: snapshot)
            }
        }
        .widgetURL(URL(string: "agenthub://live-tasks"))
    }
}

struct AgentHubApprovalsWidget: Widget {
    let kind = "AgentHubApprovalsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AgentHubSnapshotProvider()) { entry in
            ApprovalsWidgetEntryView(snapshot: entry.snapshot)
                .containerBackground(AppTheme.warmIvory, for: .widget)
        }
        .configurationDisplayName("Pending Approvals")
        .description("Review previews and confirm agent changes safely in AgentHub.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline])
    }
}

private struct ApprovalsWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(
                "\(snapshot.taskSummary.pendingApprovalsCount) Approval\(snapshot.taskSummary.pendingApprovalsCount == 1 ? "" : "s") Pending",
                systemImage: "bell.badge.fill"
            )
            .widgetURL(URL(string: "agenthub://approvals"))
        case .systemMedium:
            if let item = snapshot.pendingApprovals.first {
                VStack(alignment: .leading, spacing: 6) {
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
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        Button(intent: ReviewTaskInAppIntent(taskID: item.id.uuidString, decision: "reject")) {
                            Text("Reject")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .tint(AppTheme.softBlush)

                        Button(intent: ReviewTaskInAppIntent(taskID: item.id.uuidString, decision: "accept")) {
                            Text("Accept")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .tint(AppTheme.inkBlack)
                    }
                }
                .padding(2)
                .widgetURL(URL(string: "agenthub://approval/\(item.id.uuidString)"))
            } else {
                QuickApprovalMediumWidgetView(snapshot: snapshot)
                    .widgetURL(URL(string: "agenthub://approvals"))
            }
        default:
            PendingApprovalsSmallWidgetView(snapshot: snapshot)
                .widgetURL(URL(string: "agenthub://approvals"))
        }
    }
}

struct AgentHubAIUsageWidget: Widget {
    let kind = "AgentHubAIUsageWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AgentHubSnapshotProvider()) { entry in
            AIUsageWidgetEntryView(snapshot: entry.snapshot)
                .containerBackground(AppTheme.warmIvory, for: .widget)
        }
        .configurationDisplayName("AI Usage & Budget")
        .description("Genuine Antigravity and Gemini provider telemetry.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular])
    }
}

private struct AIUsageWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: AgentHubWidgetSnapshot

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 1) {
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
            .widgetURL(URL(string: "agenthub://ai-usage"))
        case .systemMedium:
            AIProviderOverviewMediumWidgetView(snapshot: snapshot)
                .widgetURL(URL(string: "agenthub://ai-usage"))
        case .systemLarge:
            AIUsageOverviewLargeWidgetView(snapshot: snapshot)
                .widgetURL(URL(string: "agenthub://ai-usage"))
        default:
            AIUsageSmallWidgetView(
                usage: snapshot.geminiUsage.verifiedPercentage != nil
                    ? snapshot.geminiUsage
                    : snapshot.antigravityUsage
            )
            .widgetURL(URL(string: "agenthub://ai-usage"))
        }
    }
}

struct AgentHubProjectActivityWidget: Widget {
    let kind = "AgentHubProjectActivityWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AgentHubSnapshotProvider()) { entry in
            ProjectActivityLargeWidgetView(snapshot: entry.snapshot)
                .widgetURL(URL(string: "agenthub://activity"))
                .containerBackground(AppTheme.warmIvory, for: .widget)
        }
        .configurationDisplayName("Project Activity")
        .description("Recent remote coding tasks and preview availability.")
        .supportedFamilies([.systemLarge])
    }
}

// MARK: - ActivityKit Live Activity & Dynamic Island

struct AgentHubTaskLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AgentHubActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    HStack(spacing: 6) {
                        AgentHubEnsoLogo(size: 20)
                        Text("AgentHub · \(context.attributes.projectName)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.inkBlack)
                    }
                    Spacer()
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(AppTheme.mutedVermilion)
                }

                Text(context.attributes.taskTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.inkBlack)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Image(systemName: context.state.stage.systemImage)
                        .foregroundStyle(AppTheme.mutedVermilion)
                    Text(context.state.stage.rawValue)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    Text(context.attributes.providerName)
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                Text(context.state.latestUpdate)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(2)
            }
            .padding(14)
            .activityBackgroundTint(AppTheme.warmIvory)
            .activitySystemActionForegroundColor(AppTheme.inkBlack)
            .widgetURL(URL(string: "agenthub://task/\(context.attributes.taskID.uuidString)"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        SakuraBlossomMark(size: 16)
                        Text("#\(context.attributes.displayNumber)")
                            .font(.caption.monospaced().weight(.bold))
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(AppTheme.sakuraPink)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.stage.rawValue)
                        .font(.caption.weight(.bold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.latestUpdate)
                        .font(.caption2)
                        .lineLimit(2)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    SakuraBlossomMark(size: 13)
                    Text("#\(context.attributes.displayNumber)")
                        .font(.caption2.monospaced().weight(.bold))
                }
            } compactTrailing: {
                Image(systemName: context.state.stage.systemImage)
                    .font(.caption2)
                    .foregroundStyle(AppTheme.sakuraPink)
            } minimal: {
                SakuraBlossomMark(size: 14)
            }
            .widgetURL(URL(string: "agenthub://task/\(context.attributes.taskID.uuidString)"))
        }
    }
}

// MARK: - Widget Bundle Entry Point

@main
struct AgentHubWidgetsBundle: WidgetBundle {
    var body: some Widget {
        AgentHubStatusWidget()
        AgentHubTaskSummaryWidget()
        AgentHubApprovalsWidget()
        AgentHubAIUsageWidget()
        AgentHubProjectActivityWidget()
        AgentHubTaskLiveActivity()
    }
}
