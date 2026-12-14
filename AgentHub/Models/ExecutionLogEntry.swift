import Foundation

enum LogSeverity: String, Codable, Sendable {
    case info = "INFO"
    case step = "STEP"
    case success = "PASS"
    case warning = "WARN"
    case error = "ERR"
}

enum LogEntryKind: String, Codable, Hashable, CaseIterable, Sendable {
    case log
    case plan
    case terminal
    case tool
    case thought

    var displayLabel: String {
        switch self {
        case .log: return "Log"
        case .plan: return "Plan"
        case .terminal: return "Terminal"
        case .tool: return "Tool"
        case .thought: return "Thought"
        }
    }
}

struct ExecutionLogEntry: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let stage: TaskStatus
    let severity: LogSeverity
    let entryKind: LogEntryKind
    let message: String

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        stage: TaskStatus,
        severity: LogSeverity,
        entryKind: LogEntryKind = .log,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.stage = stage
        self.severity = severity
        self.entryKind = entryKind
        self.message = message
    }
}
