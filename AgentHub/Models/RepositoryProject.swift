import Foundation

enum WebFrameworkKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case nextjs = "Next.js"
    case vite = "Vite"
    case react = "React"
    case astro = "Astro"
    case swift = "Swift / iOS"
    case nodeAPI = "Node API"

    var id: String { rawValue }

    var defaultBuildCommand: String {
        switch self {
        case .nextjs: return "npm run build"
        case .vite: return "npm run build"
        case .react: return "npm run build"
        case .astro: return "npm run build"
        case .swift: return "swift build"
        case .nodeAPI: return "npm run build"
        }
    }

    var defaultStartCommand: String {
        switch self {
        case .nextjs: return "npm run start"
        case .vite: return "npm run preview -- --host"
        case .react: return "npx serve -s build"
        case .astro: return "npm run preview"
        case .swift: return "swift test"
        case .nodeAPI: return "npm start"
        }
    }
}

struct RepositoryProject: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let owner: String
    let name: String
    let defaultBranch: String
    let framework: WebFrameworkKind
    let isPrivate: Bool
    let instructionsFile: String?
    let lastSyncedAt: Date
    let openTaskCount: Int
    let latestPreviewURL: URL?

    var fullName: String { "\(owner)/\(name)" }
}
