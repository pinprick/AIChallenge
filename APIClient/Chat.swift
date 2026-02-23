import Foundation

struct Chat: Codable, Identifiable {
    let id: UUID
    var title: String
    var messages: [Message]
    var systemInstructions: String
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "New Chat",
        messages: [Message] = [],
        systemInstructions: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.systemInstructions = systemInstructions
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct ChatSummary: Codable, Identifiable {
    let id: UUID
    var title: String
    let createdAt: Date
    var updatedAt: Date

    init(chat: Chat) {
        self.id = chat.id
        self.title = chat.title
        self.createdAt = chat.createdAt
        self.updatedAt = chat.updatedAt
    }
}
