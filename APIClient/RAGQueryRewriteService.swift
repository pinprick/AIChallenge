import Foundation

enum RAGQueryRewriteError: LocalizedError {
    case emptyOutput
    case invalidOutput

    var errorDescription: String? {
        switch self {
        case .emptyOutput:
            return "Rewrite model returned an empty retrieval query."
        case .invalidOutput:
            return "Rewrite model returned an invalid retrieval query."
        }
    }
}

struct RAGQueryRewriteService {
    private let client: any LLMClient

    init(client: any LLMClient = AppLLMClient()) {
        self.client = client
    }

    func rewrite(query: String, apiKey: String, model: String) async throws -> String {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            throw RAGQueryRewriteError.emptyOutput
        }

        let options = Options(
            format: .plainText,
            maxOutputTokens: 64,
            stopMarker: nil,
            instructions: Self.instructions,
            temperature: 0
        )
        let response = try await client.sendConversation(
            messages: [Message(role: .user, content: trimmedQuery)],
            apiKey: apiKey,
            model: model,
            options: options
        )
        return try Self.normalize(response.text, fallbackQuery: trimmedQuery)
    }

    static var instructions: String {
        """
        Rewrite the user's request into a short, precise retrieval query for searching a local codebase and project documentation.
        Preserve the original meaning, constraints, filenames, components, enums, and scope.
        Do not answer the question.
        Do not add facts that were not in the user's request.
        If the original query is already good for retrieval, keep it close to the original.
        Return only the rewritten query with no explanation, no markdown, and no extra formatting.
        """
    }

    static func normalize(_ output: String, fallbackQuery: String) throws -> String {
        var cleaned = output.trimmingCharacters(in: .whitespacesAndNewlines)
        cleaned = cleaned.replacingOccurrences(of: "```", with: "")
        cleaned = cleaned.replacingOccurrences(of: "\n", with: " ")
        cleaned = cleaned.replacingOccurrences(of: "\t", with: " ")
        while cleaned.contains("  ") {
            cleaned = cleaned.replacingOccurrences(of: "  ", with: " ")
        }

        if cleaned.hasPrefix("\""), cleaned.hasSuffix("\""), cleaned.count >= 2 {
            cleaned.removeFirst()
            cleaned.removeLast()
        }

        if cleaned.hasPrefix("'"), cleaned.hasSuffix("'"), cleaned.count >= 2 {
            cleaned.removeFirst()
            cleaned.removeLast()
        }

        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else {
            throw RAGQueryRewriteError.emptyOutput
        }

        guard cleaned.count <= max(320, fallbackQuery.count * 3) else {
            throw RAGQueryRewriteError.invalidOutput
        }

        return cleaned
    }
}
