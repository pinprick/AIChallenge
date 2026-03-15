import Foundation

protocol TokenCounter {
    func countTokens(model: String, input: Any) async throws -> Int
}

enum TokenCountMode: String, CaseIterable, Identifiable {
    case remotePreflight
    case localEstimate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .remotePreflight:
            return "Remote preflight"
        case .localEstimate:
            return "Local estimate"
        }
    }
}

struct TokenCountRequestInput: Encodable {
    let input: OpenAIClient.ResponsesInput
    let instructions: String?
}

actor RemoteTokenCounter: TokenCounter {
    private let client: OpenAIClient
    private let apiKeyProvider: () -> String?
    private var cache: [String: Int] = [:]

    init(client: OpenAIClient, apiKeyProvider: @escaping () -> String?) {
        self.client = client
        self.apiKeyProvider = apiKeyProvider
    }

    func countTokens(model: String, input: Any) async throws -> Int {
        let apiKey = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !apiKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }

        let payload = try mapInput(input)
        if isEmptyInput(payload.input) {
            return 0
        }
        let key = try cacheKey(model: model, payload: payload)
        if let cached = cache[key] {
            return cached
        }

        let tokens = try await client.countInputTokens(
            model: model,
            input: payload.input,
            instructions: payload.instructions,
            apiKey: apiKey
        )

        cache[key] = tokens
        return tokens
    }

    private func mapInput(_ input: Any) throws -> TokenCountRequestInput {
        if let text = input as? String {
            return TokenCountRequestInput(
                input: .text(text),
                instructions: nil
            )
        }

        if let messages = input as? [Message] {
            return TokenCountRequestInput(
                input: .conversation(OpenAIClient.makeAPIInputMessages(from: messages)),
                instructions: nil
            )
        }

        if let tokenInput = input as? TokenCountRequestInput {
            return tokenInput
        }

        throw OpenAIClientError.requestFailed
    }

    private func cacheKey(model: String, payload: TokenCountRequestInput) throws -> String {
        struct CachePayload: Encodable {
            let model: String
            let input: OpenAIClient.ResponsesInput
            let instructions: String?
        }

        let value = CachePayload(model: model, input: payload.input, instructions: payload.instructions)
        let data = try JSONEncoder().encode(value)
        return String(data: data, encoding: .utf8) ?? model
    }

    private func isEmptyInput(_ input: OpenAIClient.ResponsesInput) -> Bool {
        switch input {
        case .text(let text):
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .conversation(let messages):
            return messages.isEmpty
        case .items(let items):
            return items.isEmpty
        }
    }
}

struct LocalTokenCounter: TokenCounter {
    func countTokens(model: String, input: Any) async throws -> Int {
        throw OpenAIClientError.apiError("Local tokenizer is unavailable in this build.")
    }
}
