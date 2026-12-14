import Foundation
import Observation

@MainActor
@Observable
final class RemoteControlStore {
    private let client: SupabaseHTTPClient
    private let isLiveProvider: () -> Bool

    private(set) var permissionRequests: [PermissionRequestItem] = []
    private(set) var promptQueue: [PromptQueueItem] = []
    var isMutating: Bool = false
    var errorMessage: String?
    var statusMessage: String?

    init(client: SupabaseHTTPClient, isLiveProvider: @escaping () -> Bool = { false }) {
        self.client = client
        self.isLiveProvider = isLiveProvider
    }

    var pendingPermissions: [PermissionRequestItem] {
        permissionRequests.filter { $0.status == .pending }
    }

    var pendingPermissionsCount: Int {
        pendingPermissions.count
    }

    var decidedPermissions: [PermissionRequestItem] {
        permissionRequests.filter { $0.status != .pending }
    }

    func prompts(for taskID: UUID) -> [PromptQueueItem] {
        promptQueue.filter { $0.taskID == taskID }
    }

    func clearLocalState() {
        permissionRequests = []
        promptQueue = []
        errorMessage = nil
        statusMessage = nil
    }

    func refresh(profileID: UUID? = nil) async {
        guard isLiveProvider() else {
            permissionRequests = []
            promptQueue = []
            return
        }

        var permQuery = [URLQueryItem(name: "order", value: "created_at.desc"), URLQueryItem(name: "limit", value: "100")]
        var promptQuery = [
            URLQueryItem(name: "order", value: "position.asc,created_at.asc"),
            URLQueryItem(name: "limit", value: "100")
        ]
        if let profileID {
            permQuery.append(URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"))
            promptQuery.append(URLQueryItem(name: "workspace_profile_id", value: "eq.\(profileID.uuidString)"))
        }

        async let permsFetch: [PermissionRequestItem] = client.restGet("permission_requests", queryItems: permQuery)
        async let promptsFetch: [PromptQueueItem] = client.restGet("prompt_queue", queryItems: promptQuery)

        permissionRequests = (try? await permsFetch) ?? []
        promptQueue = (try? await promptsFetch) ?? []
    }

    func decidePermission(id: UUID, decision: PermissionDecisionStatus, note: String? = nil) async {
        guard decision == .accepted || decision == .rejected else { return }
        guard isLiveProvider() else {
            errorMessage = "Sign in to decide live permission requests."
            return
        }

        isMutating = true
        errorMessage = nil
        statusMessage = nil
        defer { isMutating = false }

        struct DecideBody: Encodable {
            let action = "decide"
            let permission_request_id: UUID
            let decision: String
            let note: String?
        }
        struct DecideResp: Decodable {
            let permission: PermissionRequestItem
            let worker_notified: Bool?
        }

        do {
            let resp: DecideResp = try await client.invokeFunction(
                "manage-permissions",
                body: DecideBody(permission_request_id: id, decision: decision.rawValue, note: note)
            )
            if let idx = permissionRequests.firstIndex(where: { $0.id == resp.permission.id }) {
                permissionRequests[idx] = resp.permission
            } else {
                permissionRequests.insert(resp.permission, at: 0)
            }
            statusMessage = "Sent \(decision.displayLabel.lowercased()) decision to Antigravity."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func enqueuePrompt(taskID: UUID, text: String) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard isLiveProvider() else {
            throw SupabaseClientError.unauthenticated
        }

        isMutating = true
        errorMessage = nil
        defer { isMutating = false }

        struct EnqueueBody: Encodable {
            let action = "enqueue"
            let task_id: UUID
            let prompt_text: String
        }
        struct EnqueueResp: Decodable {
            let prompt: PromptQueueItem
            let dispatched: Bool?
        }

        let res: EnqueueResp = try await client.invokeFunction(
            "manage-prompts",
            body: EnqueueBody(task_id: taskID, prompt_text: trimmed)
        )
        promptQueue.append(res.prompt)
        statusMessage = res.dispatched == true ? "Sent prompt to Antigravity in cloud." : "Instruction queued for active Antigravity session."
    }

    func editQueuedPrompt(id: UUID, newText: String) async throws {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        struct EditBody: Encodable {
            let action = "update"
            let prompt_id: UUID
            let prompt_text: String
        }
        struct EditResp: Decodable { let prompt: PromptQueueItem }
        let res: EditResp = try await client.invokeFunction("manage-prompts", body: EditBody(prompt_id: id, prompt_text: trimmed))
        if let idx = promptQueue.firstIndex(where: { $0.id == res.prompt.id }) {
            promptQueue[idx] = res.prompt
        }
    }

    func cancelQueuedPrompt(id: UUID) async throws {
        struct CancelBody: Encodable {
            let action = "cancel"
            let prompt_id: UUID
        }
        struct CancelResp: Decodable { let prompt: PromptQueueItem }
        let res: CancelResp = try await client.invokeFunction("manage-prompts", body: CancelBody(prompt_id: id))
        if let idx = promptQueue.firstIndex(where: { $0.id == res.prompt.id }) {
            promptQueue[idx] = res.prompt
        }
    }

    func pauseTask(taskID: UUID) async throws {
        struct PauseBody: Encodable {
            let action = "pause"
            let task_id: UUID
        }
        struct PauseResp: Decodable { let worker_notified: Bool? }
        _ = try await client.invokeFunction("manage-prompts", body: PauseBody(task_id: taskID)) as PauseResp
    }

    func resumeTask(taskID: UUID) async throws {
        struct ResumeBody: Encodable {
            let action = "resume"
            let task_id: UUID
        }
        struct ResumeResp: Decodable { let worker_notified: Bool? }
        _ = try await client.invokeFunction("manage-prompts", body: ResumeBody(task_id: taskID)) as ResumeResp
    }
}
