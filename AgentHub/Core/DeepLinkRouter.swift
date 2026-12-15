import Foundation

enum AgentHubDeepLink: Equatable, Sendable {
    case home
    case task(UUID)
    case approval(UUID)
    case workspaceRoute(workspaceID: UUID?, taskID: UUID?, permissionID: UUID?, windowID: String?)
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
        let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let queryWorkspaceID = queryItems.first(where: { $0.name == "workspace_id" })?.value.flatMap(UUID.init(uuidString:))
        let queryTaskID = queryItems.first(where: { $0.name == "task_id" })?.value.flatMap(UUID.init(uuidString:))
        let queryWindowID = queryItems.first(where: { $0.name == "window_id" })?.value

        switch host {
        case "home", "dashboard":
            return .home
        case "task":
            if let raw = pathParts.first, let id = UUID(uuidString: raw) {
                if queryWorkspaceID != nil || queryWindowID != nil {
                    return .workspaceRoute(workspaceID: queryWorkspaceID, taskID: id, permissionID: nil, windowID: queryWindowID)
                }
                return .task(id)
            }
            return nil
        case "approval":
            if let raw = pathParts.first, let id = UUID(uuidString: raw) {
                if queryWorkspaceID != nil || queryTaskID != nil || queryWindowID != nil {
                    return .workspaceRoute(workspaceID: queryWorkspaceID, taskID: queryTaskID, permissionID: id, windowID: queryWindowID)
                }
                return .approval(id)
            }
            return .pendingApprovals
        case "workspace":
            let wsID = pathParts.first.flatMap(UUID.init(uuidString:)) ?? queryWorkspaceID
            return .workspaceRoute(workspaceID: wsID, taskID: queryTaskID, permissionID: nil, windowID: queryWindowID)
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
