import Foundation

struct TestCaseResult: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let suiteName: String
    let testName: String
    let passed: Bool
    let durationMs: Int
    let failureMessage: String?

    init(
        id: UUID = UUID(),
        suiteName: String,
        testName: String,
        passed: Bool,
        durationMs: Int,
        failureMessage: String? = nil
    ) {
        self.id = id
        self.suiteName = suiteName
        self.testName = testName
        self.passed = passed
        self.durationMs = durationMs
        self.failureMessage = failureMessage
    }
}

struct TestRunSummary: Hashable, Codable, Sendable {
    let totalCount: Int
    let passedCount: Int
    let failedCount: Int
    let lintPassed: Bool
    let buildPassed: Bool
    let command: String
    let durationSeconds: Double
    let executedAt: Date
    let cases: [TestCaseResult]

    var allChecksPassed: Bool {
        failedCount == 0 && lintPassed && buildPassed
    }
}
