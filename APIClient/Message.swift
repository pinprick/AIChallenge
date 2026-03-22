import Foundation

enum Role: String, Codable {
    case system
    case user
    case assistant
}

struct MessageGrounding: Codable {
    let answer: String
    let sources: [RAGGroundedSource]
    let quotes: [RAGGroundedQuote]
    let isInsufficientContext: Bool

    init(
        answer: String,
        sources: [RAGGroundedSource],
        quotes: [RAGGroundedQuote],
        isInsufficientContext: Bool
    ) {
        self.answer = answer
        self.sources = sources
        self.quotes = quotes
        self.isInsufficientContext = isInsufficientContext
    }

    init?(snapshot: ChatRAGDebugSnapshot?) {
        guard let snapshot,
              let answer = snapshot.answer?.trimmingCharacters(in: .whitespacesAndNewlines),
              !answer.isEmpty || snapshot.isInsufficientContext else {
            return nil
        }

        self.answer = answer
        self.sources = snapshot.sources
        self.quotes = snapshot.quotes
        self.isInsufficientContext = snapshot.isInsufficientContext
    }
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
    let grounding: MessageGrounding?

    init(
        id: UUID = UUID(),
        chatId: UUID? = nil,
        role: Role,
        content: String,
        createdAt: Date = Date(),
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        totalTokens: Int? = nil,
        latencyMs: Int? = nil,
        grounding: MessageGrounding? = nil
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
        self.grounding = grounding
    }
}
