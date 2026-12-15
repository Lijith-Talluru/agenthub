import Foundation
import UserNotifications
#if canImport(UIKit)
import UIKit
#endif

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
    private(set) var latestAPNsDeviceTokenData: Data?
    private(set) var lastAPNsRegistrationError: String?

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

    func requestAuthorizationAndRegisterForRemoteNotifications() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        let updated = await center.notificationSettings()
        #if canImport(UIKit)
        if updated.authorizationStatus == .authorized || updated.authorizationStatus == .provisional || updated.authorizationStatus == .ephemeral {
            UIApplication.shared.registerForRemoteNotifications()
        }
        #endif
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
        latestAPNsDeviceTokenData = deviceTokenData
        lastAPNsRegistrationError = nil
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

    func syncCachedAPNsTokenIfNeeded(client: SupabaseHTTPClient) async {
        if let tokenData = latestAPNsDeviceTokenData {
            await registerAPNsToken(tokenData, client: client)
        }
    }

    func recordAPNsRegistrationError(_ error: Error) {
        lastAPNsRegistrationError = error.localizedDescription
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
        let workspaceID = (userInfo["local_workspace_id"] as? String).flatMap(UUID.init(uuidString:))
            ?? (userInfo["workspace_id"] as? String).flatMap(UUID.init(uuidString:))
        let windowID = userInfo["window_id"] as? String
        let permissionID = (userInfo["permission_request_id"] as? String).flatMap(UUID.init(uuidString:))
        let deepLinkURL = (userInfo["deep_link"] as? String).flatMap(URL.init(string:))
        let questionID = (userInfo["question_id"] as? String).flatMap(UUID.init(uuidString:))
        let actionID = response.actionIdentifier
        let textReply = (response as? UNTextInputNotificationResponse)?.userText

        await MainActor.run {
            guard let env = self.environment else { return }
            if actionID == UNNotificationDismissActionIdentifier {
                // Never treat notification dismissal as approval.
                return
            }

            if let deepLinkURL,
               actionID == UNNotificationDefaultActionIdentifier || actionID == AgentHubNotificationActionID.acceptChanges || actionID == AgentHubNotificationActionID.rejectChanges {
                env.handleDeepLink(deepLinkURL)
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
                    env.openWorkspaceRoute(workspaceID: workspaceID, taskID: taskID, permissionID: nil, windowID: windowID)
                }
            default:
                // Accept/Reject/Preview/Logs/Retry open the authenticated window & request for explicit confirmation.
                if workspaceID != nil || taskID != nil || permissionID != nil || windowID != nil {
                    env.openWorkspaceRoute(workspaceID: workspaceID, taskID: taskID, permissionID: permissionID, windowID: windowID)
                } else {
                    env.handleDeepLink(URL(string: "agenthub://notifications")!)
                }
            }
        }
    }
}
