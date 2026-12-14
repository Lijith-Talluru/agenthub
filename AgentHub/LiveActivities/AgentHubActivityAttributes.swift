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

@MainActor
final class LiveActivityCoordinator {
    func sync(tasks: [AgentTask]) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let activeTasks = tasks.filter { $0.status.isActiveExecution || $0.status == .reviewRequired }
        let activeIDs = Set(activeTasks.map(\.id))

        for activity in Activity<AgentHubActivityAttributes>.activities {
            if !activeIDs.contains(activity.attributes.taskID) {
                let finalState = AgentHubActivityAttributes.ContentState(
                    stage: .completed,
                    latestUpdate: "Task finished",
                    estimatedRemainingSeconds: nil
                )
                await activity.end(ActivityContent(state: finalState, staleDate: nil), dismissalPolicy: .default)
            }
        }

        for task in activeTasks {
            let state = AgentHubActivityAttributes.ContentState(
                stage: LiveActivityStage.from(taskStatus: task.status),
                latestUpdate: task.logs.last?.message ?? task.status.displayTitle,
                estimatedRemainingSeconds: nil
            )

            if let existing = Activity<AgentHubActivityAttributes>.activities.first(where: { $0.attributes.taskID == task.id }) {
                await existing.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(600)))
            } else {
                let attrs = AgentHubActivityAttributes(
                    taskID: task.id,
                    displayNumber: task.displayNumber,
                    projectName: task.repositoryName.components(separatedBy: "/").last ?? task.repositoryName,
                    taskTitle: task.title,
                    providerName: task.providerKind.displayName,
                    startedAt: task.createdAt
                )
                _ = try? Activity<AgentHubActivityAttributes>.request(
                    attributes: attrs,
                    content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(600)),
                    pushType: .token
                )
            }
        }
    }
}
#endif
