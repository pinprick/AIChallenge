import Foundation

enum Role: String, Codable {
    case system
    case user
    case assistant
}

struct Message: Codable, Identifiable {
    let id: UUID
    let chatId: UUID?
    let role: Role
    let content: String
    let createdAt: Date
    let inputTokens: Int?
    let outputTokens: Int?
    let totalTokens: Int?
    let latencyMs: Int?

    init(
        id: UUID = UUID(),
        chatId: UUID? = nil,
        role: Role,
        content: String,
        createdAt: Date = Date(),
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        totalTokens: Int? = nil,
        latencyMs: Int? = nil
    ) {
        self.id = id
        self.chatId = chatId
        self.role = role
        self.content = content
        self.createdAt = createdAt
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.latencyMs = latencyMs
    }
}
