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
    let input: LLMInput
    let instructions: String?
}

actor RemoteTokenCounter: TokenCounter {
    private let client: any LLMClient
    private let apiKeyProvider: () -> String?
    private var cache: [String: Int] = [:]

    init(client: any LLMClient, apiKeyProvider: @escaping () -> String?) {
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
            request: LLMTokenCountRequest(
                model: model,
                input: payload.input,
                instructions: payload.instructions,
                apiKey: apiKey
            )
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
                input: .conversation(messages),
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
            let input: LLMInput
            let instructions: String?
        }

        let value = CachePayload(model: model, input: payload.input, instructions: payload.instructions)
        let data = try JSONEncoder().encode(value)
        return String(data: data, encoding: .utf8) ?? model
    }

    private func isEmptyInput(_ input: LLMInput) -> Bool {
        switch input {
        case .text(let text):
            return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .conversation(let messages):
            return messages.isEmpty
        case .toolOutputs(let outputs):
            return outputs.isEmpty
        }
    }
}

struct LocalTokenCounter: TokenCounter {
    func countTokens(model: String, input: Any) async throws -> Int {
        let payload = try mapInput(input)
        return estimateTokens(for: payload)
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
                input: .conversation(messages),
                instructions: nil
            )
        }

        if let tokenInput = input as? TokenCountRequestInput {
            return tokenInput
        }

        throw OpenAIClientError.requestFailed
    }

    private func estimateTokens(for payload: TokenCountRequestInput) -> Int {
        let instructionChars = payload.instructions?.count ?? 0
        let inputChars: Int

        switch payload.input {
        case .text(let text):
            inputChars = text.count
        case .conversation(let messages):
            inputChars = messages.reduce(0) { partialResult, message in
                partialResult + message.content.count + message.role.rawValue.count + 6
            }
        case .toolOutputs(let outputs):
            inputChars = outputs.reduce(0) { partialResult, output in
                partialResult + output.output.count + output.callID.count + 8
            }
        }

        let totalChars = instructionChars + inputChars
        if totalChars == 0 {
            return 0
        }

        // Lightweight heuristic for providers without a remote tokenizer endpoint.
        return max(1, Int(ceil(Double(totalChars) / 4.0)))
    }
}
