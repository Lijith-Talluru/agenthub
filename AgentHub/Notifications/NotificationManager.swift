import Foundation
import UserNotifications

enum AgentHubNotificationActionID {
    static let acceptChanges = "ACCEPT_CHANGES"
    static let rejectChanges = "REJECT_CHANGES"
    static let viewPreview = "VIEW_PREVIEW"
    static let viewResults = "VIEW_RESULTS"
    static let replyToAgent = "REPLY_TO_AGENT"
    static let openConversation = "OPEN_CONVERSATION"
    static let viewLogs = "VIEW_LOGS"
    static let retryTask = "RETRY_TASK"
    static let openAIUsage = "OPEN_AI_USAGE"
    static let switchProvider = "SWITCH_PROVIDER"
    static let openBudget = "OPEN_BUDGET"
}

@MainActor
final class AgentHubNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    private weak var environment: AppEnvironment?

    init(environment: AppEnvironment? = nil) {
        self.environment = environment
        super.init()
    }

    func configure(environment: AppEnvironment) {
        self.environment = environment
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerCategories(on: center)
    }

    func registerCategories(on center: UNUserNotificationCenter = .current()) {
        let approval = UNNotificationCategory(
            identifier: AgentHubNotificationCategory.taskApproval.rawValue,
            actions: [
                UNNotificationAction(identifier: AgentHubNotificationActionID.acceptChanges, title: "Accept Changes", options: [.foreground, .authenticationRequired]),
                UNNotificationAction(identifier: AgentHubNotificationActionID.rejectChanges, title: "Reject Changes", options: [.foreground, .destructive]),
                UNNotificationAction(identifier: AgentHubNotificationActionID.viewPreview, title: "View Preview", options: [.foreground])
            ],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )

        let completed = UNNotificationCategory(
            identifier: AgentHubNotificationCategory.agentCompleted.rawValue,
            actions: [
                UNNotificationAction(identifier: AgentHubNotificationActionID.viewResults, title: "View Results", options: [.foreground]),
                UNNotificationAction(identifier: AgentHubNotificationActionID.viewPreview, title: "Open Preview", options: [.foreground])
            ],
            intentIdentifiers: []
        )

        let needsInput = UNNotificationCategory(
            identifier: AgentHubNotificationCategory.agentNeedsInput.rawValue,
            actions: [
                UNTextInputNotificationAction(identifier: AgentHubNotificationActionID.replyToAgent, title: "Reply to Agent", options: [.authenticationRequired], textInputButtonTitle: "Send", textInputPlaceholder: "Type your answer..."),
                UNNotificationAction(identifier: AgentHubNotificationActionID.openConversation, title: "Open Conversation", options: [.foreground])
            ],
            intentIdentifiers: []
        )

        let failed = UNNotificationCategory(
            identifier: AgentHubNotificationCategory.agentFailed.rawValue,
            actions: [
                UNNotificationAction(identifier: AgentHubNotificationActionID.viewLogs, title: "View Logs", options: [.foreground]),
                UNNotificationAction(identifier: AgentHubNotificationActionID.retryTask, title: "Retry Task", options: [.foreground, .authenticationRequired])
            ],
            intentIdentifiers: []
        )

        let usageWarning = UNNotificationCategory(
            identifier: AgentHubNotificationCategory.aiUsageWarning.rawValue,
            actions: [
                UNNotificationAction(identifier: AgentHubNotificationActionID.openAIUsage, title: "Open AI Usage", options: [.foreground]),
                UNNotificationAction(identifier: AgentHubNotificationActionID.switchProvider, title: "Switch Provider", options: [.foreground])
            ],
            intentIdentifiers: []
        )

        let budgetWarning = UNNotificationCategory(
            identifier: AgentHubNotificationCategory.budgetWarning.rawValue,
            actions: [
                UNNotificationAction(identifier: AgentHubNotificationActionID.openBudget, title: "Open Budget Settings", options: [.foreground])
            ],
            intentIdentifiers: []
        )

        center.setNotificationCategories([approval, completed, needsInput, failed, usageWarning, budgetWarning])
    }

    func registerAPNsToken(_ deviceTokenData: Data, client: SupabaseHTTPClient) async {
        let hexToken = deviceTokenData.map { String(format: "%02x", $0) }.joined()
        guard client.isConfigured, client.currentSession != nil else { return }

        struct Body: Encodable {
            let device_token: String
            let environment: String
        }
        struct Resp: Decodable { let ok: Bool? }

        #if DEBUG
        let env = "sandbox"
        #else
        let env = "production"
        #endif
        let _: Resp? = try? await client.invokeFunction("register-device", body: Body(device_token: hexToken, environment: env))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        let taskID = (userInfo["task_id"] as? String).flatMap(UUID.init(uuidString:))
        let questionID = (userInfo["question_id"] as? String).flatMap(UUID.init(uuidString:))
        let actionID = response.actionIdentifier
        let textReply = (response as? UNTextInputNotificationResponse)?.userText

        await MainActor.run {
            guard let env = self.environment else { return }
            if actionID == UNNotificationDismissActionIdentifier {
                // Never treat notification dismissal as approval.
                return
            }

            switch actionID {
            case AgentHubNotificationActionID.openAIUsage:
                env.handleDeepLink(URL(string: "agenthub://ai-usage")!)
            case AgentHubNotificationActionID.switchProvider:
                env.handleDeepLink(URL(string: "agenthub://ai-usage/providers")!)
            case AgentHubNotificationActionID.openBudget:
                env.handleDeepLink(URL(string: "agenthub://ai-usage/budget")!)
            case AgentHubNotificationActionID.replyToAgent:
                if let taskID, let reply = textReply, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Task {
                        _ = try? await env.taskService.answerQuestion(taskID: taskID, questionID: questionID, reply: reply)
                    }
                    env.openTask(taskID)
                }
            default:
                // Accept/Reject/Preview/Logs/Retry open the authenticated task screen for explicit confirmation.
                if let taskID {
                    env.openTask(taskID)
                } else {
                    env.handleDeepLink(URL(string: "agenthub://notifications")!)
                }
            }
        }
    }
}
