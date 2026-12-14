import Foundation

enum PreviewDeploymentStatus: String, Codable, Sendable {
    case pending = "PENDING"
    case building = "BUILDING"
    case ready = "READY"
    case failed = "FAILED"
    case notApplicable = "NOT_APPLICABLE"

    var displayTitle: String {
        switch self {
        case .pending: return "Pending"
        case .building: return "Building Preview"
        case .ready: return "Live Preview Ready"
        case .failed: return "Build Failed"
        case .notApplicable: return "Preview Not Applicable"
        }
    }
}

/// Validates that preview URLs are remote HTTPS endpoints and never localhost URLs.
enum PreviewURLValidator {
    static func isValidCloudPreviewURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return false
        }

        let disallowedHosts = ["localhost", "127.0.0.1", "0.0.0.0", "::1"]
        if disallowedHosts.contains(host) || host.hasSuffix(".local") {
            return false
        }
        return true
    }

    static func sanitizedCloudURL(from string: String) -> URL? {
        guard let url = URL(string: string), isValidCloudPreviewURL(url) else {
            return nil
        }
        return url
    }
}

struct PreviewDeployment: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let url: URL?
    let status: PreviewDeploymentStatus
    let framework: WebFrameworkKind
    let buildCommand: String
    let startCommand: String
    let revisionNumber: Int
    let updatedAt: Date
    let expiresAt: Date
    let buildLogExcerpt: [String]
    let buildErrorMessage: String?
    let mockPageTitle: String
    let mockPageHighlights: [String]

    init(
        id: UUID = UUID(),
        url: URL?,
        status: PreviewDeploymentStatus,
        framework: WebFrameworkKind,
        buildCommand: String,
        startCommand: String,
        revisionNumber: Int,
        updatedAt: Date = Date(),
        expiresAt: Date = Date().addingTimeInterval(7 * 24 * 3600),
        buildLogExcerpt: [String] = [],
        buildErrorMessage: String? = nil,
        mockPageTitle: String = "Preview Build",
        mockPageHighlights: [String] = []
    ) {
        self.id = id
        if let url, PreviewURLValidator.isValidCloudPreviewURL(url) {
            self.url = url
        } else {
            self.url = nil
        }
        self.status = status
        self.framework = framework
        self.buildCommand = buildCommand
        self.startCommand = startCommand
        self.revisionNumber = revisionNumber
        self.updatedAt = updatedAt
        self.expiresAt = expiresAt
        self.buildLogExcerpt = buildLogExcerpt
        self.buildErrorMessage = buildErrorMessage
        self.mockPageTitle = mockPageTitle
        self.mockPageHighlights = mockPageHighlights
    }
}
