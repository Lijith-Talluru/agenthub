import Foundation

enum LogSeverity: String, Codable, Sendable {
    case info = "INFO"
    case step = "STEP"
    case success = "PASS"
    case warning = "WARN"
    case error = "ERR"
}

struct ExecutionLogEntry: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let stage: TaskStatus
    let severity: LogSeverity
    let message: String

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        stage: TaskStatus,
        severity: LogSeverity,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.stage = stage
        self.severity = severity
        self.message = message
    }
}
