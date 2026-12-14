import Foundation

// MARK: - Shared App / Widget / Live Activity Models (Non-Secret Cached Snapshots)

struct AgentStatusSnapshot: Codable, Hashable, Sendable {
    let activeAgentsCount: Int
    let availableProvidersCount: Int
    let currentHeadline: String
    let activeProviderName: String?
    let updatedAt: Date
}

struct TaskSummarySnapshot: Codable, Hashable, Sendable {
    let activeCount: Int
    let completedTodayCount: Int
    let totalCompletedCount: Int
    let failedCount: Int
    let pendingApprovalsCount: Int
    let latestProjectName: String?
    let latestHeadline: String?
}

struct TaskApprovalSnapshot: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let displayNumber: Int
    let projectName: String
    let taskTitle: String
    let shortSummary: String
    let testsPassed: Bool
    let testSummaryText: String
    let hasReadyPreview: Bool
    let previewURL: URL?
    let updatedAt: Date
}

enum QuotaHealthState: String, Codable, Hashable, Sendable {
    case healthy = "Healthy"
    case warning = "Approaching Limit"
    case exhausted = "Quota Exhausted"
    case rateLimited = "Rate Limited"
    case unavailable = "Usage unavailable"
}

/// Tracks Gemini and Antigravity separately without combining incompatible quota types.
struct AIProviderUsage: Identifiable, Codable, Hashable, Sendable {
    var id: String { providerKind.rawValue }
    let providerKind: CodingProviderKind
    let providerDisplayName: String

    // Separate quota & expenditure metrics (nil = genuinely unavailable, never fabricated)
    let apiTokensUsed: Int?
    let apiTokensLimit: Int?
    let apiRequestsUsed: Int?
    let apiRequestsLimit: Int?
    let subscriptionUsagePercent: Int?
    let rateLimitStatus: String
    let resetTime: Date?
    let estimatedCostUSD: Double?
    let actualBilledCostUSD: Double?
    let healthState: QuotaHealthState
    let historicalDailyTokens: [Int]
    let updatedAt: Date

    /// Verified percentage ONLY when official numeric quota exists; nil otherwise ("Usage unavailable").
    var verifiedPercentage: Int? {
        if let sub = subscriptionUsagePercent {
            return min(max(sub, 0), 100)
        }
        if let used = apiTokensUsed, let limit = apiTokensLimit, limit > 0 {
            return Int((Double(used) / Double(limit) * 100.0).rounded())
        }
        if let reqUsed = apiRequestsUsed, let reqLimit = apiRequestsLimit, reqLimit > 0 {
            return Int((Double(reqUsed) / Double(reqLimit) * 100.0).rounded())
        }
        return nil
    }

    var remainingQuotaDescription: String {
        if healthState == .unavailable || verifiedPercentage == nil {
            return "Usage unavailable"
        }
        if let used = apiTokensUsed, let limit = apiTokensLimit {
            let remaining = max(0, limit - used)
            return "\(remaining.formatted()) tokens left"
        }
        if let pct = verifiedPercentage {
            return "\(max(0, 100 - pct))% remaining"
        }
        return "Usage unavailable"
    }
}

struct AIProviderStatus: Identifiable, Codable, Hashable, Sendable {
    var id: String { providerKind.rawValue }
    let providerKind: CodingProviderKind
    let isConfigured: Bool
    let isAvailable: Bool
    let isRateLimited: Bool
    let statusMessage: String
    let lastCheckedAt: Date
}

struct BudgetSummary: Codable, Hashable, Sendable {
    var monthlyLimitUSD: Double
    var estimatedSpendUSD: Double
    var actualBilledSpendUSD: Double?
    var warningThresholds: [Int]
    var stopNewTasksWhenReached: Bool
    var autoFallbackEnabled: Bool

    var remainingBudgetUSD: Double {
        max(0, monthlyLimitUSD - estimatedSpendUSD)
    }

    var utilizationPercent: Int {
        guard monthlyLimitUSD > 0 else { return 0 }
        return Int((estimatedSpendUSD / monthlyLimitUSD * 100.0).rounded())
    }

    var isBudgetReached: Bool {
        monthlyLimitUSD > 0 && estimatedSpendUSD >= monthlyLimitUSD
    }
}

struct ProjectActivityItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let taskID: UUID
    let displayNumber: Int
    let projectName: String
    let title: String
    let status: TaskStatus
    let hasPreview: Bool
    let updatedAt: Date
}

// MARK: - Notification Categories & Events

enum AgentHubNotificationCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case taskApproval = "TASK_APPROVAL"
    case agentCompleted = "AGENT_COMPLETED"
    case agentNeedsInput = "AGENT_NEEDS_INPUT"
    case agentFailed = "AGENT_FAILED"
    case agentProgress = "AGENT_PROGRESS"
    case aiUsageWarning = "AI_USAGE_WARNING"
    case budgetWarning = "BUDGET_WARNING"

    var id: String { rawValue }

    var headerTitle: String {
        switch self {
        case .taskApproval: return "SparkFlow — Approval Required"
        case .agentCompleted: return "SparkFlow — Task Completed"
        case .agentNeedsInput: return "SparkFlow — Agent Needs You"
        case .agentFailed: return "SparkFlow — Task Failed"
        case .agentProgress: return "SparkFlow — Task Update"
        case .aiUsageWarning: return "SparkFlow — AI Usage Warning"
        case .budgetWarning: return "SparkFlow — Budget Warning"
        }
    }

    var actionTitles: [String] {
        switch self {
        case .taskApproval: return ["Accept Changes", "Reject Changes", "View Preview"]
        case .agentCompleted: return ["View Results", "Open Preview"]
        case .agentNeedsInput: return ["Reply to Agent", "Open Conversation"]
        case .agentFailed: return ["View Logs", "Retry Task"]
        case .agentProgress: return ["View Live Task"]
        case .aiUsageWarning: return ["Open AI Usage", "Switch Provider"]
        case .budgetWarning: return ["Open Budget Settings"]
        }
    }
}

struct NotificationEvent: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let category: AgentHubNotificationCategory
    let title: String
    let subtitle: String
    let body: String
    let projectName: String?
    let taskID: UUID?
    let providerKind: CodingProviderKind?
    let metadataBadge: String?
    let timestamp: Date
    var isRead: Bool
}

enum ProgressNotificationFrequency: String, CaseIterable, Codable, Identifiable, Sendable {
    case allUpdates = "All Updates"
    case milestonesOnly = "Milestones Only"
    case minimal = "Minimal (Start & Finish)"

    var id: String { rawValue }
}

enum NotificationPermissionState: String, Codable, Sendable {
    case notDetermined = "Not Requested"
    case authorized = "Authorized"
    case denied = "Disabled in iOS Settings"
}

struct NotificationPreferences: Codable, Equatable, Sendable {
    var taskCompletionAlerts: Bool = true
    var approvalAlerts: Bool = true
    var agentFailureAlerts: Bool = true
    var agentProgressAlerts: Bool = true
    var progressFrequency: ProgressNotificationFrequency = .milestonesOnly
    var aiQuotaWarnings: Bool = true
    var quotaThresholdPercent: Int = 80
    var budgetAlerts: Bool = true
    var quietHoursEnabled: Bool = false
    var quietHoursStartHour: Int = 22
    var quietHoursEndHour: Int = 7
    var playSounds: Bool = true
    var showContentPreviews: Bool = true
    var geminiAlertsEnabled: Bool = true
    var antigravityAlertsEnabled: Bool = true
}

// MARK: - Live Activity Execution Stages (No Fabricated Percentages)

enum LiveActivityStage: String, CaseIterable, Codable, Identifiable, Sendable {
    case taskQueued = "Task Queued"
    case initializingEnvironment = "Initializing Environment"
    case cloningRepository = "Cloning Repository"
    case analyzingCode = "Analyzing Code"
    case generatingChanges = "Generating Changes"
    case runningTests = "Running Tests"
    case preparingPreview = "Preparing Preview"
    case waitingForApproval = "Waiting for Approval"
    case completed = "Completed"
    case failed = "Failed"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .taskQueued: return "clock"
        case .initializingEnvironment: return "shippingbox"
        case .cloningRepository: return "arrow.down.doc"
        case .analyzingCode: return "magnifyingglass"
        case .generatingChanges: return "sparkles"
        case .runningTests: return "checkmark.shield"
        case .preparingPreview: return "safari"
        case .waitingForApproval: return "eye.circle.fill"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    static func from(taskStatus: TaskStatus) -> LiveActivityStage {
        switch taskStatus {
        case .queued: return .taskQueued
        case .starting: return .initializingEnvironment
        case .cloning: return .cloningRepository
        case .coding, .revisionRequested, .paused: return .generatingChanges
        case .waitingPermission: return .waitingForApproval
        case .testing: return .runningTests
        case .buildingPreview: return .preparingPreview
        case .reviewRequired: return .waitingForApproval
        case .approved, .pushing, .prCreated, .completed: return .completed
        case .failed, .cancelled: return .failed
        }
    }
}

struct LiveTaskActivitySnapshot: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let displayNumber: Int
    let projectName: String
    let taskTitle: String
    let stage: LiveActivityStage
    let latestUpdate: String
    let startedAt: Date
    let estimatedRemainingSeconds: TimeInterval? // Only populated when reliably available
    let providerKind: CodingProviderKind
}

enum WidgetCacheState: String, CaseIterable, Codable, Sendable {
    case ready = "Ready"
    case unavailableUsage = "Unavailable Quota"
    case offline = "Offline Cached"
    case empty = "Empty"
    case loading = "Loading"
}

/// Complete timestamped snapshot designed for App Group sharing with `AgentHubWidgets`.
struct AgentHubWidgetSnapshot: Codable, Hashable, Sendable {
    let generatedAt: Date
    let cacheState: WidgetCacheState
    let agentStatus: AgentStatusSnapshot
    let taskSummary: TaskSummarySnapshot
    let pendingApprovals: [TaskApprovalSnapshot]
    let geminiUsage: AIProviderUsage
    let antigravityUsage: AIProviderUsage
    let providerStatuses: [AIProviderStatus]
    let budget: BudgetSummary
    let recentActivity: [ProjectActivityItem]
}
