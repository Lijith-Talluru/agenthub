import XCTest
@testable import AgentHub

@MainActor
final class AgentHubTests: XCTestCase {

    func testTaskStatusLifecycleCompletenessAndTransitions() {
        XCTAssertEqual(TaskStatus.allCases.count, 14)
        XCTAssertTrue(TaskStatus.queued.canTransition(to: .starting))
        XCTAssertTrue(TaskStatus.reviewRequired.canTransition(to: .revisionRequested))
        XCTAssertTrue(TaskStatus.reviewRequired.canTransition(to: .approved))
        XCTAssertTrue(TaskStatus.approved.canTransition(to: .pushing))
        XCTAssertTrue(TaskStatus.pushing.canTransition(to: .prCreated))
        XCTAssertTrue(TaskStatus.prCreated.canTransition(to: .completed))
        XCTAssertFalse(TaskStatus.completed.canTransition(to: .coding))
    }

    func testProviderAbstractionKeepsSDKAndManagedSeparate() {
        let registry = MockCodingProviderRegistry()
        let sdk = registry.profile(for: .antigravitySDK)
        let managed = registry.profile(for: .futureManagedAntigravity)
        let gemini = registry.profile(for: .gemini)

        XCTAssertFalse(sdk.isManagedRemoteAgentsAPI)
        XCTAssertTrue(sdk.isReadyInPhase1Mock)
        XCTAssertTrue(managed.isManagedRemoteAgentsAPI)
        XCTAssertFalse(managed.isReadyInPhase1Mock)
        XCTAssertFalse(CodingProviderKind.futureManagedAntigravity.isSelectableForNewTasks)
        XCTAssertTrue(gemini.isReadyInPhase1Mock)
    }

    func testPreviewURLValidatorRejectsLocalhostAndInsecureURLs() {
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "http://localhost:3000")!))
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "https://localhost:3000")!))
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "https://127.0.0.1:5173")!))
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "https://my-mac.local")!))
        XCTAssertFalse(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "http://preview.example.com")!))

        XCTAssertTrue(PreviewURLValidator.isValidCloudPreviewURL(URL(string: "https://rev2-storefront.agenthub-preview.example.com")!))

        let rejectedDeployment = PreviewDeployment(
            url: URL(string: "http://localhost:3000"),
            status: .ready,
            framework: .nextjs,
            buildCommand: "npm run build",
            startCommand: "npm start",
            revisionNumber: 1
        )
        XCTAssertNil(rejectedDeployment.url)
    }

    func testIterativeFeedbackAndApprovalFlowPreservesHistory() async throws {
        let service = MockTaskService()
        let reviewTask = try XCTUnwrap(service.tasks.first(where: { $0.status == .reviewRequired }))
        let originalMessageCount = reviewTask.messages.count
        let originalRevision = reviewTask.revisionCount

        let revised = try await service.requestChanges(
            taskID: reviewTask.id,
            feedback: "Make the primary button rounded-xl and add aria-label."
        )
        XCTAssertEqual(revised.status, .revisionRequested)
        XCTAssertEqual(revised.revisionCount, originalRevision + 1)
        XCTAssertEqual(revised.messages.count, originalMessageCount + 1)

        let approved = try await service.approveVersion(taskID: reviewTask.id)
        XCTAssertEqual(approved.status, .approved)

        let pushed = try await service.approveAndPush(taskID: reviewTask.id)
        XCTAssertEqual(pushed.status, .pushing)
        XCTAssertNotNil(pushed.commitSHA)

        let prTask = try await service.createPullRequest(
            taskID: reviewTask.id,
            title: "Add annual billing toggle",
            body: "Approved from AgentHub iOS"
        )
        XCTAssertEqual(prTask.status, .completed)
        XCTAssertNotNil(prTask.pullRequestNumber)
        XCTAssertNotNil(prTask.pullRequestURL)
    }

    func testNoHardcodedBackendCredentialsInDefaultSettings() {
        let defaults = BackendReadinessSettings.default
        XCTAssertTrue(defaults.supabaseProjectURL.isEmpty)
        XCTAssertTrue(defaults.supabaseAnonKeyPlaceholder.isEmpty)
        XCTAssertFalse(defaults.isSupabaseConfigured)
    }
}
