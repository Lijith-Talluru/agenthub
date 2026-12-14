import Foundation

enum WebFrameworkKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case nextjs = "Next.js"
    case vite = "Vite"
    case react = "React"
    case astro = "Astro"
    case swift = "Swift / iOS"
    case nodeAPI = "Node API"
    case pythonAPI = "Python API"
    case fullStack = "Full-Stack"

    var id: String { rawValue }

    var defaultBuildCommand: String {
        switch self {
        case .nextjs: return "npm run build"
        case .vite: return "npm run build"
        case .react: return "npm run build"
        case .astro: return "npm run build"
        case .swift: return "swift build"
        case .nodeAPI: return "npm run build"
        case .pythonAPI: return "pytest"
        case .fullStack: return "npm run build"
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
        case .pythonAPI: return "uvicorn app.main:app"
        case .fullStack: return "npm run start"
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
    var defaultProvider: CodingProviderKind
    var workspaceProfileID: UUID?
    var githubConnectionID: UUID?

    init(
        id: UUID,
        owner: String,
        name: String,
        defaultBranch: String,
        framework: WebFrameworkKind,
        isPrivate: Bool,
        instructionsFile: String?,
        lastSyncedAt: Date,
        openTaskCount: Int,
        latestPreviewURL: URL?,
        defaultProvider: CodingProviderKind = .antigravitySDK,
        workspaceProfileID: UUID? = nil,
        githubConnectionID: UUID? = nil
    ) {
        self.id = id
        self.owner = owner
        self.name = name
        self.defaultBranch = defaultBranch
        self.framework = framework
        self.isPrivate = isPrivate
        self.instructionsFile = instructionsFile
        self.lastSyncedAt = lastSyncedAt
        self.openTaskCount = openTaskCount
        self.latestPreviewURL = latestPreviewURL
        self.defaultProvider = defaultProvider
        self.workspaceProfileID = workspaceProfileID
        self.githubConnectionID = githubConnectionID
    }

    var fullName: String { "\(owner)/\(name)" }
}
