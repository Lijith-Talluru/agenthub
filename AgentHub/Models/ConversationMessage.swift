import Foundation

enum MessageSender: String, Codable, Sendable {
    case user
    case agent
    case system
}

struct ConversationMessage: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let sender: MessageSender
    let authorLabel: String
    let text: String
    let timestamp: Date
    let revisionTag: Int?
    let relatedPreviewURL: URL?

    init(
        id: UUID = UUID(),
        sender: MessageSender,
        authorLabel: String,
        text: String,
        timestamp: Date = Date(),
        revisionTag: Int? = nil,
        relatedPreviewURL: URL? = nil
    ) {
        self.id = id
        self.sender = sender
        self.authorLabel = authorLabel
        self.text = text
        self.timestamp = timestamp
        self.revisionTag = revisionTag
        self.relatedPreviewURL = relatedPreviewURL
    }
}
