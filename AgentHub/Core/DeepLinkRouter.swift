import Foundation

enum AgentHubDeepLink: Equatable, Sendable {
    case home
    case task(UUID)
    case approval(UUID)
    case preview(UUID)
    case pendingApprovals
    case liveTasks
    case notifications
    case notificationPreferences
    case aiUsage
    case providerManagement
    case budgetSettings
    case widgetGallery
    case agentActivity
    case settings

    static func parse(url: URL) -> AgentHubDeepLink? {
        guard let scheme = url.scheme?.lowercased(), scheme == "agenthub" || scheme == "sparkflow" else { return nil }
        let host = url.host?.lowercased() ?? ""
        let pathParts = url.pathComponents.filter { $0 != "/" }

        switch host {
        case "home", "dashboard":
            return .home
        case "task":
            if let raw = pathParts.first, let id = UUID(uuidString: raw) {
                return .task(id)
            }
            return nil
        case "approval":
            if let raw = pathParts.first, let id = UUID(uuidString: raw) {
                return .approval(id)
            }
            return .pendingApprovals
        case "preview":
            if let raw = pathParts.first, let id = UUID(uuidString: raw) {
                return .preview(id)
            }
            return nil
        case "approvals":
            return .pendingApprovals
        case "live-tasks":
            return .liveTasks
        case "notifications":
            return pathParts.first == "preferences" ? .notificationPreferences : .notifications
        case "ai-usage":
            if pathParts.first == "providers" { return .providerManagement }
            if pathParts.first == "budget" { return .budgetSettings }
            return .aiUsage
        case "widgets":
            return .widgetGallery
        case "activity":
            return .agentActivity
        case "settings":
            return .settings
        default:
            return nil
        }
    }
}
