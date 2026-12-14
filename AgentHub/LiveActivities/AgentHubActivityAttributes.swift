import Foundation

#if canImport(ActivityKit)
import ActivityKit

struct AgentHubActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var stage: LiveActivityStage
        var latestUpdate: String
        var estimatedRemainingSeconds: TimeInterval?
    }

    var taskID: UUID
    var displayNumber: Int
    var projectName: String
    var taskTitle: String
    var providerName: String
    var startedAt: Date
}
#endif
