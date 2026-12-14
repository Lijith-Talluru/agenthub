import Foundation

/// Exact remote coding task lifecycle states shared between iOS and the future cloud worker.
enum TaskStatus: String, CaseIterable, Codable, Identifiable, Sendable {
    case queued = "QUEUED"
    case starting = "STARTING"
    case cloning = "CLONING"
    case coding = "CODING"
    case waitingPermission = "WAITING_PERMISSION"
    case paused = "PAUSED"
    case testing = "TESTING"
    case buildingPreview = "BUILDING_PREVIEW"
    case reviewRequired = "REVIEW_REQUIRED"
    case revisionRequested = "REVISION_REQUESTED"
    case approved = "APPROVED"
    case pushing = "PUSHING"
    case prCreated = "PR_CREATED"
    case completed = "COMPLETED"
    case failed = "FAILED"
    case cancelled = "CANCELLED"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .queued: return "Queued"
        case .starting: return "Starting Worker"
        case .cloning: return "Cloning Repo"
        case .coding: return "Coding"
        case .waitingPermission: return "Permission Needed"
        case .paused: return "Paused"
        case .testing: return "Running Tests"
        case .buildingPreview: return "Building Preview"
        case .reviewRequired: return "Review Required"
        case .revisionRequested: return "Revision Requested"
        case .approved: return "Approved"
        case .pushing: return "Pushing Branch"
        case .prCreated: return "PR Created"
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .cancelled: return "Cancelled"
        }
    }

    var systemImage: String {
        switch self {
        case .queued: return "clock"
        case .starting: return "bolt.horizontal.circle"
        case .cloning: return "arrow.down.doc"
        case .coding: return "chevron.left.forwardslash.chevron.right"
        case .waitingPermission: return "hand.raised.fill"
        case .paused: return "pause.circle.fill"
        case .testing: return "checkmark.shield"
        case .buildingPreview: return "hammer"
        case .reviewRequired: return "eye.circle.fill"
        case .revisionRequested: return "arrow.triangle.2.circlepath"
        case .approved: return "hand.thumbsup.fill"
        case .pushing: return "arrow.up.circle"
        case .prCreated: return "arrow.triangle.pull"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        case .cancelled: return "xmark.circle.fill"
        }
    }

    /// True while a cloud worker would be actively executing steps without waiting for user input.
    var isActiveExecution: Bool {
        switch self {
        case .queued, .starting, .cloning, .coding, .waitingPermission, .testing, .buildingPreview, .revisionRequested, .pushing:
            return true
        case .paused, .reviewRequired, .approved, .prCreated, .completed, .failed, .cancelled:
            return false
        }
    }

    var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled:
            return true
        default:
            return false
        }
    }

    var canCancel: Bool {
        switch self {
        case .queued, .starting, .cloning, .coding, .waitingPermission, .paused, .testing, .buildingPreview, .reviewRequired, .revisionRequested:
            return true
        case .approved, .pushing, .prCreated, .completed, .failed, .cancelled:
            return false
        }
    }

    /// Ordered primary progression stages displayed in the task lifecycle stepper.
    static var primaryStepperStages: [TaskStatus] {
        [
            .queued,
            .starting,
            .cloning,
            .coding,
            .testing,
            .buildingPreview,
            .reviewRequired,
            .approved,
            .pushing,
            .prCreated,
            .completed
        ]
    }

    var stepperIndex: Int {
        if self == .revisionRequested || self == .waitingPermission || self == .paused {
            return Self.primaryStepperStages.firstIndex(of: .coding) ?? 3
        }
        return Self.primaryStepperStages.firstIndex(of: self) ?? 0
    }

    func canTransition(to next: TaskStatus) -> Bool {
        if next == .cancelled && canCancel { return true }
        if next == .failed && isActiveExecution { return true }

        switch (self, next) {
        case (.queued, .starting),
             (.starting, .cloning),
             (.cloning, .coding),
             (.coding, .testing),
             (.testing, .buildingPreview),
             (.buildingPreview, .reviewRequired),
             (.reviewRequired, .revisionRequested),
             (.revisionRequested, .coding),
             (.revisionRequested, .testing),
             (.reviewRequired, .approved),
             (.approved, .pushing),
             (.pushing, .prCreated),
             (.pushing, .completed),
             (.prCreated, .completed):
            return true
        default:
            return false
        }
    }
}
