import Foundation

enum SupportChatMessageRole: String, Codable {
    case user
    case assistant

    var title: String {
        switch self {
        case .user:
            return "User"
        case .assistant:
            return "Assistant"
        }
    }
}

struct SupportChatMessage: Identifiable {
    let id: UUID
    let role: SupportChatMessageRole
    let text: String
    let createdAt: Date
    let debugInfo: SupportAnswerDebugInfo?

    init(
        id: UUID = UUID(),
        role: SupportChatMessageRole,
        text: String,
        createdAt: Date = Date(),
        debugInfo: SupportAnswerDebugInfo? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.createdAt = createdAt
        self.debugInfo = debugInfo
    }
}

struct SupportRequest: Equatable {
    let userId: String
    let ticketId: String
    let question: String

    var trimmedUserId: String {
        userId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedTicketId: String {
        ticketId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedQuestion: String {
        question.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct SupportUserContext {
    let requestedUserId: String
    let toolName: String
    let payload: [String: RawJSONValue]

    var prettyPrinted: String {
        RawJSONValue.object(payload).prettyPrintedString() ?? "{}"
    }
}

struct SupportTicketContext {
    let requestedTicketId: String
    let toolName: String
    let payload: [String: RawJSONValue]

    var prettyPrinted: String {
        RawJSONValue.object(payload).prettyPrintedString() ?? "{}"
    }
}

struct SupportContext {
    let user: SupportUserContext?
    let ticket: SupportTicketContext?
    let ticketMatchesUser: Bool?
    let ragChunks: [RAGSearchResult]
    let warnings: [String]
    let ragDebugSnapshot: ChatRAGDebugSnapshot?
}

struct SupportPromptAssembly: Equatable {
    let systemInstructions: String
    let userPrompt: String

    var combinedPrompt: String {
        """
        [System Instructions]
        \(systemInstructions)

        [User Prompt]
        \(userPrompt)
        """
    }
}

struct SupportAnswerDebugInfo {
    let request: SupportRequest
    let context: SupportContext
    let prompt: SupportPromptAssembly
    let answer: String
    let llmModel: String
    let trace: AgentRunTrace
}

struct SupportAssistantResult {
    let answerText: String
    let supportContext: SupportContext
    let debugInfo: SupportAnswerDebugInfo

    var answer: String { answerText }
}

enum SupportAssistantError: LocalizedError, Equatable {
    case emptyUserId
    case emptyTicketId
    case emptyQuestion
    case missingAPIKey
    case llmFailure(String)

    var errorDescription: String? {
        switch self {
        case .emptyUserId:
            return "Enter a user ID before sending the request."
        case .emptyTicketId:
            return "Enter a ticket ID before sending the request."
        case .emptyQuestion:
            return "Enter a question for the support assistant."
        case .missingAPIKey:
            return "Missing API key. Please enter your API key in Settings."
        case .llmFailure(let message):
            return "Failed to generate a support answer: \(message)"
        }
    }
}

struct SupportMCPToolConfiguration {
    let supportContextCandidates: [String]
    let userLookupCandidates: [String]
    let ticketLookupCandidates: [String]

    static let `default` = SupportMCPToolConfiguration(
        supportContextCandidates: [
            "get_support_context",
            "support_context",
            "fetch_support_context"
        ],
        userLookupCandidates: [
            "get_user_by_id",
            "get_user",
            "user_by_id",
            "lookup_user",
            "fetch_user"
        ],
        ticketLookupCandidates: [
            "get_ticket_by_id",
            "get_ticket",
            "ticket_by_id",
            "lookup_ticket",
            "fetch_ticket"
        ]
    )
}
