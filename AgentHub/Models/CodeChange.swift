import Foundation

enum FileChangeKind: String, Codable, Sendable {
    case added = "Added"
    case modified = "Modified"
    case deleted = "Deleted"

    var badgeText: String {
        switch self {
        case .added: return "A"
        case .modified: return "M"
        case .deleted: return "D"
        }
    }
}

enum DiffLineKind: String, Codable, Sendable {
    case context
    case addition
    case deletion
    case hunkHeader
}

struct DiffLine: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let oldLineNumber: Int?
    let newLineNumber: Int?
    let kind: DiffLineKind
    let content: String

    init(
        id: UUID = UUID(),
        oldLineNumber: Int? = nil,
        newLineNumber: Int? = nil,
        kind: DiffLineKind,
        content: String
    ) {
        self.id = id
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.kind = kind
        self.content = content
    }
}

struct CodeChangeFile: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let path: String
    let kind: FileChangeKind
    let additions: Int
    let deletions: Int
    let summary: String
    let diffLines: [DiffLine]

    init(
        id: UUID = UUID(),
        path: String,
        kind: FileChangeKind,
        additions: Int,
        deletions: Int,
        summary: String,
        diffLines: [DiffLine]
    ) {
        self.id = id
        self.path = path
        self.kind = kind
        self.additions = additions
        self.deletions = deletions
        self.summary = summary
        self.diffLines = diffLines
    }

    var fileName: String {
        URL(fileURLWithPath: path).lastPathComponent
    }

    var directoryPath: String {
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent().path
        return dir == "." ? "" : dir
    }
}
