import Foundation
import Observation
import UserNotifications

@MainActor
@Observable
final class AIUsageStore {
    var geminiUsage: AIProviderUsage
    var antigravityUsage: AIProviderUsage
    var providerStatuses: [AIProviderStatus]
    var budget: BudgetSummary
    var isAntigravityQuotaSimulatedUnavailable: Bool = false {
        didSet { rebuildMockAntigravityUsage() }
    }

    init() {
        let now = Date()
        self.geminiUsage = AIProviderUsage(
            providerKind: .gemini,
            providerDisplayName: "Gemini",
            apiTokensUsed: 720_000,
            apiTokensLimit: 1_000_000,
            apiRequestsUsed: 418,
            apiRequestsLimit: 1_500,
            subscriptionUsagePercent: nil,
            rateLimitStatus: "60 RPM · Normal",
            resetTime: now.addingTimeInterval(5 * 3600 + 1800),
            estimatedCostUSD: 14.40,
            actualBilledCostUSD: 13.85,
            healthState: .healthy,
            historicalDailyTokens: [82_000, 105_000, 94_000, 132_000, 118_000, 98_000, 91_000],
            updatedAt: now
        )

        self.antigravityUsage = AIProviderUsage(
            providerKind: .antigravitySDK,
            providerDisplayName: "Antigravity",
            apiTokensUsed: nil,
            apiTokensLimit: nil,
            apiRequestsUsed: 64,
            apiRequestsLimit: nil,
            subscriptionUsagePercent: nil,
            rateLimitStatus: "Quota telemetry unavailable (SDK runtime)",
            resetTime: nil,
            estimatedCostUSD: nil,
            actualBilledCostUSD: nil,
            healthState: .unavailable,
            historicalDailyTokens: [],
            updatedAt: now
        )

        self.providerStatuses = [
            AIProviderStatus(
                providerKind: .gemini,
                isConfigured: true,
                isAvailable: true,
                isRateLimited: false,
                statusMessage: "Healthy · 72% token quota used",
                lastCheckedAt: now
            ),
            AIProviderStatus(
                providerKind: .antigravitySDK,
                isConfigured: true,
                isAvailable: true,
                isRateLimited: false,
                statusMessage: "Container SDK ready · Usage unavailable",
                lastCheckedAt: now
            ),
            AIProviderStatus(
                providerKind: .futureManagedAntigravity,
                isConfigured: false,
                isAvailable: false,
                isRateLimited: false,
                statusMessage: "Reserved adapter · Not enabled",
                lastCheckedAt: now
            )
        ]

        self.budget = BudgetSummary(
            monthlyLimitUSD: 25.00,
            estimatedSpendUSD: 14.40,
            actualBilledSpendUSD: 13.85,
            warningThresholds: [50, 80, 90, 100],
            stopNewTasksWhenReached: true,
            autoFallbackEnabled: false
        )
    }

    var allUsages: [AIProviderUsage] {
        [geminiUsage, antigravityUsage]
    }

    var canStartNewTaskUnderBudget: Bool {
        !(budget.stopNewTasksWhenReached && budget.isBudgetReached)
    }

    func refreshFromSupabase(client: SupabaseHTTPClient) async {
        guard client.isConfigured, client.currentSession != nil else { return }

        struct UsageRecordDTO: Decodable {
            let provider_kind: String
            let tokens_used: Int?
            let requests_count: Int
            let estimated_cost_usd: Double?
            let telemetry_available: Bool
            let notes: String?
            let created_at: Date
        }

        guard let rows: [UsageRecordDTO] = try? await client.restGet(
            "ai_usage_records",
            queryItems: [
                URLQueryItem(name: "order", value: "created_at.desc"),
                URLQueryItem(name: "limit", value: "200")
            ]
        ) else {
            return
        }

        let now = Date()
        let geminiRows = rows.filter { $0.provider_kind == CodingProviderKind.gemini.rawValue }
        let antigravityRows = rows.filter { $0.provider_kind == CodingProviderKind.antigravitySDK.rawValue }

        let geminiTelemetryRows = geminiRows.filter(\.telemetry_available)
        let geminiTokens = geminiTelemetryRows.compactMap(\.tokens_used).reduce(0, +)
        let geminiRequests = geminiRows.map(\.requests_count).reduce(0, +)
        let geminiCost = geminiTelemetryRows.compactMap(\.estimated_cost_usd).reduce(0, +)

        geminiUsage = AIProviderUsage(
            providerKind: .gemini,
            providerDisplayName: "Gemini",
            apiTokensUsed: geminiTelemetryRows.isEmpty ? nil : geminiTokens,
            apiTokensLimit: nil,
            apiRequestsUsed: geminiRows.isEmpty ? nil : geminiRequests,
            apiRequestsLimit: nil,
            subscriptionUsagePercent: nil,
            rateLimitStatus: geminiTelemetryRows.isEmpty ? "Usage unavailable" : "Recorded API telemetry",
            resetTime: nil,
            estimatedCostUSD: geminiTelemetryRows.isEmpty ? nil : geminiCost,
            actualBilledCostUSD: nil,
            healthState: geminiTelemetryRows.isEmpty ? .unavailable : .healthy,
            historicalDailyTokens: [],
            updatedAt: now
        )

        let agTelemetryRows = antigravityRows.filter(\.telemetry_available)
        let agTokens = agTelemetryRows.compactMap(\.tokens_used).reduce(0, +)
        let agRequests = antigravityRows.map(\.requests_count).reduce(0, +)
        let agCost = agTelemetryRows.compactMap(\.estimated_cost_usd).reduce(0, +)

        antigravityUsage = AIProviderUsage(
            providerKind: .antigravitySDK,
            providerDisplayName: "Antigravity",
            apiTokensUsed: agTelemetryRows.isEmpty ? nil : agTokens,
            apiTokensLimit: nil,
            apiRequestsUsed: antigravityRows.isEmpty ? nil : agRequests,
            apiRequestsLimit: nil,
            subscriptionUsagePercent: nil,
            rateLimitStatus: agTelemetryRows.isEmpty ? "Usage unavailable" : "Recorded SDK telemetry",
            resetTime: nil,
            estimatedCostUSD: agTelemetryRows.isEmpty ? nil : agCost,
            actualBilledCostUSD: nil,
            healthState: agTelemetryRows.isEmpty ? .unavailable : .healthy,
            historicalDailyTokens: [],
            updatedAt: now
        )

        let totalEstimated = (geminiTelemetryRows.isEmpty ? 0 : geminiCost) + (agTelemetryRows.isEmpty ? 0 : agCost)
        budget.estimatedSpendUSD = totalEstimated
    }

    /// Evaluates fallback only when explicitly enabled by the user. Never silently switches when disabled.
    func evaluateFallback(from requested: CodingProviderKind) -> (resolved: CodingProviderKind, notice: String?) {
        let currentStatus = providerStatuses.first(where: { $0.providerKind == requested })
        let currentUsage = requested == .gemini ? geminiUsage : antigravityUsage
        let needsFallback = (currentStatus?.isRateLimited == true)
            || currentUsage.healthState == .exhausted
            || currentUsage.healthState == .rateLimited

        guard needsFallback else {
            return (requested, nil)
        }

        guard budget.autoFallbackEnabled else {
            return (requested, "\(requested.displayName) is rate-limited/exhausted and automatic fallback is disabled.")
        }

        let candidate: CodingProviderKind = (requested == .gemini) ? .antigravitySDK : .gemini
        let candidateStatus = providerStatuses.first(where: { $0.providerKind == candidate })
        if candidateStatus?.isConfigured == true && candidateStatus?.isAvailable == true && candidateStatus?.isRateLimited == false {
            return (candidate, "Switched from \(requested.displayName) to \(candidate.displayName) with task context preserved.")
        }

        return (requested, "No configured fallback provider is currently available.")
    }

    func simulateGeminiQuotaExhaustion() {
        let now = Date()
        geminiUsage = AIProviderUsage(
            providerKind: .gemini,
            providerDisplayName: "Gemini",
            apiTokensUsed: 1_000_000,
            apiTokensLimit: 1_000_000,
            apiRequestsUsed: 1_500,
            apiRequestsLimit: 1_500,
            subscriptionUsagePercent: nil,
            rateLimitStatus: "Quota Exhausted · 429",
            resetTime: now.addingTimeInterval(3 * 3600),
            estimatedCostUSD: 20.00,
            actualBilledCostUSD: 19.20,
            healthState: .exhausted,
            historicalDailyTokens: [120_000, 140_000, 130_000, 155_000, 160_000, 145_000, 150_000],
            updatedAt: now
        )
        if let idx = providerStatuses.firstIndex(where: { $0.providerKind == .gemini }) {
            providerStatuses[idx] = AIProviderStatus(
                providerKind: .gemini,
                isConfigured: true,
                isAvailable: false,
                isRateLimited: true,
                statusMessage: "Quota Exhausted (100%)",
                lastCheckedAt: now
            )
        }
    }

    func restoreHealthyQuotas() {
        let now = Date()
        geminiUsage = AIProviderUsage(
            providerKind: .gemini,
            providerDisplayName: "Gemini",
            apiTokensUsed: 720_000,
            apiTokensLimit: 1_000_000,
            apiRequestsUsed: 418,
            apiRequestsLimit: 1_500,
            subscriptionUsagePercent: nil,
            rateLimitStatus: "60 RPM · Normal",
            resetTime: now.addingTimeInterval(5 * 3600 + 1800),
            estimatedCostUSD: 14.40,
            actualBilledCostUSD: 13.85,
            healthState: .healthy,
            historicalDailyTokens: [82_000, 105_000, 94_000, 132_000, 118_000, 98_000, 91_000],
            updatedAt: now
        )
        if let idx = providerStatuses.firstIndex(where: { $0.providerKind == .gemini }) {
            providerStatuses[idx] = AIProviderStatus(
                providerKind: .gemini,
                isConfigured: true,
                isAvailable: true,
                isRateLimited: false,
                statusMessage: "Healthy · 72% token quota used",
                lastCheckedAt: now
            )
        }
    }

    private func rebuildMockAntigravityUsage() {
        let now = Date()
        antigravityUsage = AIProviderUsage(
            providerKind: .antigravitySDK,
            providerDisplayName: "Antigravity",
            apiTokensUsed: nil,
            apiTokensLimit: nil,
            apiRequestsUsed: 64,
            apiRequestsLimit: nil,
            subscriptionUsagePercent: nil,
            rateLimitStatus: isAntigravityQuotaSimulatedUnavailable
                ? "Usage unavailable"
                : "Quota telemetry unavailable (SDK runtime)",
            resetTime: nil,
            estimatedCostUSD: nil,
            actualBilledCostUSD: nil,
            healthState: .unavailable,
            historicalDailyTokens: [],
            updatedAt: now
        )
    }
}

@MainActor
@Observable
final class NotificationCenterStore {
    var events: [NotificationEvent]
    var preferences: NotificationPreferences = NotificationPreferences()
    var permissionState: NotificationPermissionState = .notDetermined
    var hasRequestedPermissionOnce: Bool = false

    init() {
        let now = Date()
        let reviewTaskID = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let completedTaskID = UUID(uuidString: "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC")!
        let codingTaskID = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        let failedTaskID = UUID(uuidString: "DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD")!

        self.events = [
            NotificationEvent(
                id: UUID(),
                category: .taskApproval,
                title: "Your login page redesign is ready!",
                subtitle: "SwaplyOne · Login page redesigned",
                body: "12/12 tests passed · HTTPS Preview ready for review.",
                projectName: "swaply-team/SwaplyOne",
                taskID: reviewTaskID,
                providerKind: .gemini,
                metadataBadge: "Preview Ready",
                timestamp: now.addingTimeInterval(-120),
                isRead: false
            ),
            NotificationEvent(
                id: UUID(),
                category: .agentNeedsInput,
                title: "Should the analytics chart default to 30 days?",
                subtitle: "acme-web/analytics-vite · API integration",
                body: "AntigravitySDKProvider paused for your design preference.",
                projectName: "acme-web/analytics-vite",
                taskID: codingTaskID,
                providerKind: .antigravitySDK,
                metadataBadge: "Input Needed",
                timestamp: now.addingTimeInterval(-260),
                isRead: false
            ),
            NotificationEvent(
                id: UUID(),
                category: .agentCompleted,
                title: "PR #42 opened for mobile-landing-react",
                subtitle: "kairo-labs/mobile-landing-react · 9/9 tests passed",
                body: "Branch agenthub/hero-waitlist-e5f6 pushed. Merge awaits explicit approval.",
                projectName: "kairo-labs/mobile-landing-react",
                taskID: completedTaskID,
                providerKind: .gemini,
                metadataBadge: "PR #42",
                timestamp: now.addingTimeInterval(-720),
                isRead: true
            ),
            NotificationEvent(
                id: UUID(),
                category: .agentFailed,
                title: "Checkout SDK strict type upgrade failed",
                subtitle: "swaply-team/SwaplyOne · Stage: Preparing Preview",
                body: "TS2345 in src/lib/checkoutClient.ts:42 (2 tests failed).",
                projectName: "swaply-team/SwaplyOne",
                taskID: failedTaskID,
                providerKind: .antigravitySDK,
                metadataBadge: "Build Error",
                timestamp: now.addingTimeInterval(-6400),
                isRead: true
            ),
            NotificationEvent(
                id: UUID(),
                category: .aiUsageWarning,
                title: "Gemini reached 72% of token quota",
                subtitle: "280,000 tokens remaining · Resets in 5h 30m",
                body: "Approaching your 80% warning threshold.",
                projectName: nil,
                taskID: nil,
                providerKind: .gemini,
                metadataBadge: "72% Quota",
                timestamp: now.addingTimeInterval(-1800),
                isRead: false
            ),
            NotificationEvent(
                id: UUID(),
                category: .budgetWarning,
                title: "Estimated monthly AI spend at \$14.40 / \$25.00",
                subtitle: "58% of configured monthly budget",
                body: "Estimated spend is tracked separately from actual billed invoices.",
                projectName: nil,
                taskID: nil,
                providerKind: nil,
                metadataBadge: "58% Budget",
                timestamp: now.addingTimeInterval(-3600),
                isRead: true
            )
        ]
    }

    var unreadCount: Int {
        events.filter { !$0.isRead }.count
    }

    func markRead(_ id: UUID) {
        if let idx = events.firstIndex(where: { $0.id == id }) {
            events[idx].isRead = true
        }
    }

    func markAllRead() {
        for idx in events.indices {
            events[idx].isRead = true
        }
    }

    func appendEvent(_ event: NotificationEvent) {
        events.insert(event, at: 0)
    }

    func refreshPermissionStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            permissionState = .authorized
        case .denied:
            permissionState = .denied
        case .notDetermined:
            permissionState = .notDetermined
        @unknown default:
            permissionState = .notDetermined
        }
    }

    /// Requests permission ONLY if status is `.notDetermined` and we have not repeatedly prompted.
    func requestPermissionIfAllowed() async {
        await refreshPermissionStatus()
        guard permissionState == .notDetermined, !hasRequestedPermissionOnce else {
            return
        }
        hasRequestedPermissionOnce = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        await refreshPermissionStatus()
    }
}

enum WidgetSnapshotFactory {
    @MainActor
    static func buildSnapshot(
        tasks: [AgentTask],
        usageStore: AIUsageStore,
        state: WidgetCacheState = .ready
    ) -> AgentHubWidgetSnapshot {
        let now = Date()

        if state == .empty {
            let emptyUsage = AIProviderUsage(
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
            )
            return AgentHubWidgetSnapshot(
                generatedAt: now,
                cacheState: .empty,
                agentStatus: AgentStatusSnapshot(activeAgentsCount: 0, availableProvidersCount: 2, currentHeadline: "No active agents", activeProviderName: nil, updatedAt: now),
                taskSummary: TaskSummarySnapshot(activeCount: 0, completedTodayCount: 0, totalCompletedCount: 0, failedCount: 0, pendingApprovalsCount: 0, latestProjectName: nil, latestHeadline: nil),
                pendingApprovals: [],
                geminiUsage: emptyUsage,
                antigravityUsage: usageStore.antigravityUsage,
                providerStatuses: usageStore.providerStatuses,
                budget: usageStore.budget,
                recentActivity: []
            )
        }

        let activeTasks = tasks.filter { $0.status.isActiveExecution }
        let completedTasks = tasks.filter { $0.status == .completed || $0.status == .prCreated || $0.status == .approved }
        let failedTasks = tasks.filter { $0.status == .failed }
        let approvalTasks = tasks.filter { $0.status == .reviewRequired }

        let approvals = approvalTasks.map { task in
            TaskApprovalSnapshot(
                id: task.id,
                displayNumber: task.displayNumber,
                projectName: task.repositoryName.components(separatedBy: "/").last ?? task.repositoryName,
                taskTitle: task.title,
                shortSummary: task.preview?.mockPageTitle ?? "Updated code and ran verification checks",
                testsPassed: task.testSummary?.allChecksPassed ?? true,
                testSummaryText: task.testSummary.map { "\($0.passedCount)/\($0.totalCount) tests passed" } ?? "Checks ready",
                hasReadyPreview: task.hasReadyPreview,
                previewURL: task.preview?.url,
                updatedAt: task.updatedAt
            )
        }

        let activity = tasks.prefix(5).map { task in
            ProjectActivityItem(
                id: UUID(),
                taskID: task.id,
                displayNumber: task.displayNumber,
                projectName: task.repositoryName.components(separatedBy: "/").last ?? task.repositoryName,
                title: task.title,
                status: task.status,
                hasPreview: task.hasReadyPreview,
                updatedAt: task.updatedAt
            )
        }

        let geminiForState: AIProviderUsage = (state == .unavailableUsage)
            ? AIProviderUsage(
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
            )
            : usageStore.geminiUsage

        let latestTask = tasks.sorted { $0.updatedAt > $1.updatedAt }.first

        return AgentHubWidgetSnapshot(
            generatedAt: now,
            cacheState: state,
            agentStatus: AgentStatusSnapshot(
                activeAgentsCount: activeTasks.count,
                availableProvidersCount: usageStore.providerStatuses.filter { $0.isAvailable }.count,
                currentHeadline: activeTasks.isEmpty ? "Idle · Ready" : "\(activeTasks.count) Agent\(activeTasks.count == 1 ? "" : "s") Working",
                activeProviderName: activeTasks.first?.providerKind.displayName,
                updatedAt: now
            ),
            taskSummary: TaskSummarySnapshot(
                activeCount: activeTasks.count,
                completedTodayCount: completedTasks.count,
                totalCompletedCount: completedTasks.count,
                failedCount: failedTasks.count,
                pendingApprovalsCount: approvalTasks.count,
                latestProjectName: latestTask?.repositoryName.components(separatedBy: "/").last,
                latestHeadline: latestTask?.title
            ),
            pendingApprovals: approvals,
            geminiUsage: geminiForState,
            antigravityUsage: usageStore.antigravityUsage,
            providerStatuses: usageStore.providerStatuses,
            budget: usageStore.budget,
            recentActivity: activity
        )
    }
}
