import Foundation

struct LocalLLMClient: LLMClient {
    private enum EndpointKind {
        case openAICompatible(URL)
        case ollamaGenerate(URL)
    }

    private struct ChatRequestBody: Encodable {
        struct TransportMessage: Encodable {
            let role: String
            let content: String
        }

        let model: String
        let messages: [TransportMessage]
        let systemPrompt: String?
        let temperature: Double?
        let maxTokens: Int?

        enum CodingKeys: String, CodingKey {
            case model
            case messages
            case systemPrompt = "system_prompt"
            case temperature
            case maxTokens = "max_tokens"
        }
    }

    private struct OllamaGenerateRequestBody: Encodable {
        let model: String
        let prompt: String
        let stream: Bool
        let system: String?
        let options: OllamaOptions?

        struct OllamaOptions: Encodable {
            let temperature: Double?
            let numPredict: Int?

            enum CodingKeys: String, CodingKey {
                case temperature
                case numPredict = "num_predict"
            }
        }
    }

    private struct ChatResponseBody: Decodable {
        struct Usage: Decodable {
            let inputTokens: Int?
            let outputTokens: Int?

            enum CodingKeys: String, CodingKey {
                case inputTokens = "input_tokens"
                case outputTokens = "output_tokens"
            }
        }

        struct Choice: Decodable {
            struct MessagePayload: Decodable {
                let content: String?
            }

            let message: MessagePayload?
            let text: String?
        }

        let output: String?
        let text: String?
        let response: String?
        let choices: [Choice]?
        let usage: Usage?
    }

    let configuration: LLMEndpointConfiguration
    private let session: URLSession

    init(configuration: LLMEndpointConfiguration, session: URLSession = .shared) {
        self.configuration = configuration
        self.session = session
    }

    var capabilities: LLMCapabilities { .localHTTP }

    func send(request: LLMRequest) async throws -> LLMResponse {
        let model = request.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            throw OpenAIClientError.apiError("Missing model. Enter your Ollama model name in Settings.")
        }

        let messages = normalizeMessages(from: request.input)
        let body = ChatRequestBody(
            model: model,
            messages: messages.map { ChatRequestBody.TransportMessage(role: $0.role.rawValue, content: $0.content) },
            systemPrompt: request.options.instructions,
            temperature: request.options.temperature,
            maxTokens: request.options.maxOutputTokens
        )

        debugLog("request model=\(model) messages=\(messages.count) endpoint=\(configuration.baseURL?.absoluteString ?? "nil")")
        let payload = try await performChatRequest(body: body, apiKey: request.apiKey)
        let text = extractText(from: payload)
        guard !text.isEmpty else {
            debugLog("response missing_output")
            throw OpenAIClientError.missingOutput
        }

        debugLog("response ok chars=\(text.count) input_tokens=\(payload.usage?.inputTokens ?? 0) output_tokens=\(payload.usage?.outputTokens ?? 0)")
        return LLMResponse(
            text: applyStopMarkerIfNeeded(text, marker: request.options.stopMarker),
            usage: LLMUsage(
                inputTokens: payload.usage?.inputTokens ?? 0,
                outputTokens: payload.usage?.outputTokens ?? 0
            )
        )
    }

    func sendTools(request: LLMToolRequest) async throws -> LLMToolResponse {
        let response = try await send(
            request: LLMRequest(
                model: request.model,
                input: request.input,
                apiKey: request.apiKey,
                options: request.options
            )
        )

        return LLMToolResponse(
            responseID: UUID().uuidString,
            text: response.text,
            usage: response.usage,
            toolCalls: []
        )
    }

    func countInputTokens(request: LLMTokenCountRequest) async throws -> Int {
        throw OpenAIClientError.apiError("Remote token counting is unavailable for the selected LLM provider.")
    }

    private func performChatRequest(body: ChatRequestBody, apiKey: String?) async throws -> ChatResponseBody {
        let endpoint = try resolvedEndpoint()
        switch endpoint {
        case .openAICompatible(let url):
            var request = makeRequest(url: url, apiKey: apiKey)
            request.httpBody = try JSONEncoder().encode(body)
            return try await decodeResponse(for: request)
        case .ollamaGenerate(let url):
            let prompt = makeOllamaPrompt(messages: body.messages)
            let ollamaBody = OllamaGenerateRequestBody(
                model: body.model,
                prompt: prompt,
                stream: false,
                system: body.systemPrompt,
                options: .init(
                    temperature: body.temperature,
                    numPredict: body.maxTokens
                )
            )

            var request = makeRequest(url: url, apiKey: apiKey)
            request.httpBody = try JSONEncoder().encode(ollamaBody)
            return try await decodeResponse(for: request)
        }
    }

    private func normalizeMessages(from input: LLMInput) -> [Message] {
        switch input {
        case .text(let text):
            return [Message(role: .user, content: text)]
        case .conversation(let messages):
            return messages
        case .toolOutputs(let outputs):
            return outputs.map { Message(role: .assistant, content: $0.output) }
        }
    }

    private func extractText(from payload: ChatResponseBody) -> String {
        if let output = payload.output?.trimmingCharacters(in: .whitespacesAndNewlines), !output.isEmpty {
            return output
        }
        if let text = payload.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text
        }
        if let response = payload.response?.trimmingCharacters(in: .whitespacesAndNewlines), !response.isEmpty {
            return response
        }

        let choices = payload.choices ?? []
        for choice in choices {
            if let content = choice.message?.content?.trimmingCharacters(in: .whitespacesAndNewlines), !content.isEmpty {
                return content
            }
            if let text = choice.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return text
            }
        }

        return ""
    }

    private func applyStopMarkerIfNeeded(_ text: String, marker: String?) -> String {
        guard let marker, !marker.isEmpty, let range = text.range(of: marker) else {
            return text
        }
        return String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func resolvedEndpoint() throws -> EndpointKind {
        guard let baseURL = configuration.baseURL else {
            throw OpenAIClientError.invalidURL
        }

        let normalizedPath = baseURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        if normalizedPath == "api/generate" {
            return .ollamaGenerate(baseURL)
        }

        if normalizedPath.isEmpty {
            return .openAICompatible(baseURL.appending(path: "v1/chat/completions"))
        }

        return .openAICompatible(baseURL)
    }

    private func makeOllamaPrompt(messages: [ChatRequestBody.TransportMessage]) -> String {
        messages.map { message in
            let roleLabel: String
            switch message.role {
            case "system":
                roleLabel = "System"
            case "assistant":
                roleLabel = "Assistant"
            default:
                roleLabel = "User"
            }
            return "\(roleLabel): \(message.content)"
        }.joined(separator: "\n\n")
    }

    private func makeRequest(url: URL, apiKey: String?) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: configuration.timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let trimmedAPIKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedAPIKey.isEmpty {
            request.setValue("Bearer \(trimmedAPIKey)", forHTTPHeaderField: "Authorization")
        }

        return request
    }

    private func decodeResponse(for request: URLRequest) async throws -> ChatResponseBody {
        do {
            let (data, response) = try await session.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
                let message = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let fallback = "HTTP \(httpResponse.statusCode)"
                debugLog("response error status=\(httpResponse.statusCode) body=\(message ?? "<empty>")")
                throw OpenAIClientError.apiError(message?.isEmpty == false ? "\(fallback): \(message!)" : fallback)
            }

            do {
                return try JSONDecoder().decode(ChatResponseBody.self, from: data)
            } catch {
                let raw = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "<empty>"
                debugLog("decode_failed body=\(raw)")
                throw OpenAIClientError.apiError("Failed to decode local LLM response: \(raw)")
            }
        } catch let error as OpenAIClientError {
            throw error
        } catch {
            debugLog("transport_failed error=\(error.localizedDescription)")
            throw OpenAIClientError.apiError(error.localizedDescription)
        }
    }

    private func debugLog(_ message: String) {
        guard AppSettings.verboseLogging() else { return }
        print("🧠 LocalLLM \(message)")
    }
}
