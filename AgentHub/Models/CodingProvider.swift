import Foundation

/// Distinguishes the three provider abstractions required by the architecture.
/// Explicitly keeps AntigravitySDKProvider separate from FutureManagedAntigravityProvider.
enum CodingProviderKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case gemini = "GeminiProvider"
    case antigravitySDK = "AntigravitySDKProvider"
    case futureManagedAntigravity = "FutureManagedAntigravityProvider"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gemini:
            return "Gemini"
        case .antigravitySDK:
            return "Antigravity SDK"
        case .futureManagedAntigravity:
            return "Managed Antigravity (Future)"
        }
    }

    var providerClassName: String { rawValue }

    var shortBadge: String {
        switch self {
        case .gemini: return "Gemini"
        case .antigravitySDK: return "Antigravity"
        case .futureManagedAntigravity: return "Managed (Soon)"
        }
    }

    var isSelectableForNewTasks: Bool {
        switch self {
        case .gemini, .antigravitySDK:
            return true
        case .futureManagedAntigravity:
            return false
        }
    }

    var defaultModel: String {
        switch self {
        case .gemini:
            return "gemini-2.5-pro"
        case .antigravitySDK:
            return "antigravity-agent-sdk-v1"
        case .futureManagedAntigravity:
            return "managed-remote-agent-tbd"
        }
    }

    var availableModels: [String] {
        switch self {
        case .gemini:
            return ["gemini-2.5-pro", "gemini-2.5-flash"]
        case .antigravitySDK:
            return ["antigravity-agent-sdk-v1", "antigravity-agent-fast"]
        case .futureManagedAntigravity:
            return ["managed-remote-agent-tbd"]
        }
    }
}

/// Protocol representing a coding provider capability descriptor on the iOS side.
/// Actual LLM / SDK execution runs only in the server-side cloud worker in Phase 3+.
protocol CodingProviderDescriptor: Sendable {
    var kind: CodingProviderKind { get }
    var integrationBoundaryNote: String { get }
    var isManagedRemoteAgentsAPI: Bool { get }
    var isReadyInPhase1Mock: Bool { get }
    var capabilities: [String] { get }
}

struct CodingProviderProfile: Identifiable, Hashable, CodingProviderDescriptor, Sendable {
    var id: String { kind.rawValue }
    let kind: CodingProviderKind
    let subtitle: String
    let integrationBoundaryNote: String
    let isManagedRemoteAgentsAPI: Bool
    let isReadyInPhase1Mock: Bool
    let capabilities: [String]
    let statusLabel: String
}
