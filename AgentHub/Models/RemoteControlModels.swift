import Foundation

struct PermissionOptionItem: Identifiable, Codable, Hashable, Sendable {
    var id: String { optionId }
    let optionId: String
    let name: String
    let kind: String
}

enum PermissionDecisionStatus: String, Codable, Hashable, Sendable {
    case pending = "PENDING"
    case accepted = "ACCEPTED"
    case rejected = "REJECTED"
    case expired = "EXPIRED"
    case cancelled = "CANCELLED"

    var displayLabel: String {
        switch self {
        case .pending: return "Awaiting Decision"
        case .accepted: return "Accepted"
        case .rejected: return "Rejected"
        case .expired: return "Expired"
        case .cancelled: return "Cancelled"
        }
    }
}

enum PermissionRiskLevel: String, Codable, Hashable, Sendable {
    case low
    case medium
    case high
    case critical

    var displayLabel: String { rawValue.uppercased() }
}

struct PermissionRequestItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let taskID: UUID
    let localWorkspaceID: UUID?
    let windowID: String?
    let workspacePath: String?
    let projectName: String?
    let acpSessionID: String?
    let toolCallID: String
    let rpcRequestID: String
    let toolName: String
    let actionTitle: String
    let commandLine: String?
    let argumentsSummary: String?
    let affectedFiles: [String]
    let riskLevel: PermissionRiskLevel
    let options: [PermissionOptionItem]
    let status: PermissionDecisionStatus
    let decisionOptionID: String?
    let decisionNote: String?
    let decidedAt: Date?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, arguments, options, status
        case taskID = "task_id"
        case localWorkspaceID = "local_workspace_id"
        case windowID = "window_id"
        case workspacePath = "workspace_path"
        case projectName = "project_name"
        case acpSessionID = "acp_session_id"
        case toolCallID = "tool_call_id"
        case rpcRequestID = "rpc_request_id"
        case toolName = "tool_name"
        case actionTitle = "action_title"
        case commandLine = "command_line"
        case affectedFiles = "affected_files"
        case riskLevel = "risk_level"
        case decisionOptionID = "decision_option_id"
        case decisionNote = "decision_note"
        case decidedAt = "decided_at"
        case createdAt = "created_at"
    }

    init(
        id: UUID,
        taskID: UUID,
        localWorkspaceID: UUID? = nil,
        windowID: String? = nil,
        workspacePath: String? = nil,
        projectName: String? = nil,
        acpSessionID: String? = nil,
        toolCallID: String,
        rpcRequestID: String,
        toolName: String,
        actionTitle: String,
        commandLine: String?,
        argumentsSummary: String?,
        affectedFiles: [String],
        riskLevel: PermissionRiskLevel,
        options: [PermissionOptionItem],
        status: PermissionDecisionStatus,
        decisionOptionID: String? = nil,
        decisionNote: String? = nil,
        decidedAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.taskID = taskID
        self.localWorkspaceID = localWorkspaceID
        self.windowID = windowID
        self.workspacePath = workspacePath
        self.projectName = projectName
        self.acpSessionID = acpSessionID
        self.toolCallID = toolCallID
        self.rpcRequestID = rpcRequestID
        self.toolName = toolName
        self.actionTitle = actionTitle
        self.commandLine = commandLine
        self.argumentsSummary = argumentsSummary
        self.affectedFiles = affectedFiles
        self.riskLevel = riskLevel
        self.options = options
        self.status = status
        self.decisionOptionID = decisionOptionID
        self.decisionNote = decisionNote
        self.decidedAt = decidedAt
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        taskID = try c.decode(UUID.self, forKey: .taskID)
        localWorkspaceID = try? c.decodeIfPresent(UUID.self, forKey: .localWorkspaceID)
        windowID = try? c.decodeIfPresent(String.self, forKey: .windowID)
        workspacePath = try? c.decodeIfPresent(String.self, forKey: .workspacePath)
        projectName = try? c.decodeIfPresent(String.self, forKey: .projectName)
        acpSessionID = try? c.decodeIfPresent(String.self, forKey: .acpSessionID)
        toolCallID = (try? c.decode(String.self, forKey: .toolCallID)) ?? ""
        rpcRequestID = (try? c.decode(String.self, forKey: .rpcRequestID)) ?? ""
        toolName = try c.decode(String.self, forKey: .toolName)
        actionTitle = try c.decode(String.self, forKey: .actionTitle)
        commandLine = try? c.decodeIfPresent(String.self, forKey: .commandLine)
        affectedFiles = (try? c.decode([String].self, forKey: .affectedFiles)) ?? []
        riskLevel = (try? c.decode(PermissionRiskLevel.self, forKey: .riskLevel)) ?? .medium
        options = (try? c.decode([PermissionOptionItem].self, forKey: .options)) ?? []
        status = (try? c.decode(PermissionDecisionStatus.self, forKey: .status)) ?? .pending
        decisionOptionID = try? c.decodeIfPresent(String.self, forKey: .decisionOptionID)
        decisionNote = try? c.decodeIfPresent(String.self, forKey: .decisionNote)
        decidedAt = try? c.decodeIfPresent(Date.self, forKey: .decidedAt)
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()

        if let rawArgs = try? c.decodeIfPresent([String: String].self, forKey: .arguments), !rawArgs.isEmpty {
            argumentsSummary = rawArgs
                .sorted(by: { $0.key < $1.key })
                .map { "\($0.key): \($0.value)" }
                .joined(separator: "\n")
        } else {
            argumentsSummary = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(taskID, forKey: .taskID)
        try c.encodeIfPresent(localWorkspaceID, forKey: .localWorkspaceID)
        try c.encodeIfPresent(windowID, forKey: .windowID)
        try c.encodeIfPresent(workspacePath, forKey: .workspacePath)
        try c.encodeIfPresent(projectName, forKey: .projectName)
        try c.encodeIfPresent(acpSessionID, forKey: .acpSessionID)
        try c.encode(toolCallID, forKey: .toolCallID)
        try c.encode(rpcRequestID, forKey: .rpcRequestID)
        try c.encode(toolName, forKey: .toolName)
        try c.encode(actionTitle, forKey: .actionTitle)
        try c.encodeIfPresent(commandLine, forKey: .commandLine)
        try c.encode(affectedFiles, forKey: .affectedFiles)
        try c.encode(riskLevel, forKey: .riskLevel)
        try c.encode(options, forKey: .options)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(decisionOptionID, forKey: .decisionOptionID)
        try c.encodeIfPresent(decisionNote, forKey: .decisionNote)
        try c.encodeIfPresent(decidedAt, forKey: .decidedAt)
        try c.encode(createdAt, forKey: .createdAt)
    }
}

enum PromptQueueStatus: String, Codable, Hashable, Sendable {
    case queued = "QUEUED"
    case running = "RUNNING"
    case completed = "COMPLETED"
    case cancelled = "CANCELLED"
    case failed = "FAILED"

    var displayLabel: String {
        switch self {
        case .queued: return "Queued"
        case .running: return "Running"
        case .completed: return "Completed"
        case .cancelled: return "Cancelled"
        case .failed: return "Failed"
        }
    }
}

struct PromptQueueItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let taskID: UUID
    let localWorkspaceID: UUID?
    let windowID: String?
    let acpSessionID: String?
    var promptText: String
    var status: PromptQueueStatus
    let position: Int
    let errorMessage: String?
    let createdAt: Date
    let startedAt: Date?
    let completedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, status, position
        case taskID = "task_id"
        case localWorkspaceID = "local_workspace_id"
        case windowID = "window_id"
        case acpSessionID = "acp_session_id"
        case promptText = "prompt_text"
        case errorMessage = "error_message"
        case createdAt = "created_at"
        case startedAt = "started_at"
        case completedAt = "completed_at"
    }

    init(
        id: UUID,
        taskID: UUID,
        localWorkspaceID: UUID? = nil,
        windowID: String? = nil,
        acpSessionID: String? = nil,
        promptText: String,
        status: PromptQueueStatus,
        position: Int,
        errorMessage: String?,
        createdAt: Date,
        startedAt: Date?,
        completedAt: Date?
    ) {
        self.id = id
        self.taskID = taskID
        self.localWorkspaceID = localWorkspaceID
        self.windowID = windowID
        self.acpSessionID = acpSessionID
        self.promptText = promptText
        self.status = status
        self.position = position
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.completedAt = completedAt
    }
}
