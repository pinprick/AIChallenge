import Foundation

struct OllamaRequestMapper {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct Options: Encodable {
        let temperature: Double?
        let numPredict: Int?
        let topK: Int?
        let topP: Double?
        let repeatPenalty: Double?
        let numCtx: Int?

        enum CodingKeys: String, CodingKey {
            case temperature
            case numPredict = "num_predict"
            case topK = "top_k"
            case topP = "top_p"
            case repeatPenalty = "repeat_penalty"
            case numCtx = "num_ctx"
        }
    }

    struct ChatBody: Encodable {
        let model: String
        let messages: [Message]
        let stream: Bool
        let options: Options?
    }

    struct GenerateBody: Encodable {
        let model: String
        let prompt: String
        let stream: Bool
        let system: String?
        let options: Options?
    }

    static func mapChat(model: String, messages: [Message], generation: LLMGenerationConfig) -> (ChatBody, String) {
        let options = mapOptions(from: generation)
        let summary = makeSummary(schema: "ollama.chat", messages: messages, generation: generation)
        return (
            ChatBody(model: model, messages: messages, stream: false, options: options),
            summary
        )
    }

    static func mapGenerate(
        model: String,
        messages: [Message],
        instructions: String?,
        generation: LLMGenerationConfig
    ) -> (GenerateBody, String) {
        let options = mapOptions(from: generation)
        let summary = makeSummary(schema: "ollama.generate", messages: messages, generation: generation)
        return (
            GenerateBody(
                model: model,
                prompt: buildPrompt(from: messages),
                stream: false,
                system: instructions,
                options: options
            ),
            summary
        )
    }

    private static func mapOptions(from generation: LLMGenerationConfig) -> Options? {
        let options = Options(
            temperature: generation.temperature,
            numPredict: generation.maxTokens,
            topK: generation.topK,
            topP: generation.topP,
            repeatPenalty: generation.repeatPenalty,
            numCtx: generation.contextWindow
        )

        if options.temperature == nil,
           options.numPredict == nil,
           options.topK == nil,
           options.topP == nil,
           options.repeatPenalty == nil,
           options.numCtx == nil {
            return nil
        }
        return options
    }

    private static func buildPrompt(from messages: [Message]) -> String {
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

    private static func makeSummary(schema: String, messages: [Message], generation: LLMGenerationConfig) -> String {
        let roles = messages.map(\.role).joined(separator: ",")
        let params = generation.summaryPairs()
            .map { "\($0)=\($1)" }
            .joined(separator: ", ")
        return [
            "schema=\(schema)",
            "messages=\(messages.count)",
            "roles=[\(roles)]",
            params.isEmpty ? "generation=none" : "generation={\(params)}"
        ].joined(separator: " ")
    }
}

struct LocalLLMClient: LLMClient {
    private enum EndpointKind {
        case openAICompatible(URL)
        case ollamaChat(URL)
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
        let topP: Double?

        enum CodingKeys: String, CodingKey {
            case model
            case messages
            case systemPrompt = "system_prompt"
            case temperature
            case maxTokens = "max_tokens"
            case topP = "top_p"
        }
    }

    private struct ChatResponseBody: Decodable {
        struct MessagePayload: Decodable {
            let content: String?
        }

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

        let message: MessagePayload?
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
            maxTokens: request.options.maxOutputTokens,
            topP: request.options.topP
        )

        let payload = try await performChatRequest(body: body, generation: request.options.generation, apiKey: request.apiKey)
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

    private func performChatRequest(
        body: ChatRequestBody,
        generation: LLMGenerationConfig,
        apiKey: String?
    ) async throws -> ChatResponseBody {
        let endpoint = try resolvedEndpoint()
        switch endpoint {
        case .openAICompatible(let url):
            debugLog(
                "request provider=localHTTP model=\(body.model) endpoint=\(url.absoluteString) schema=openai.chat messages=\(body.messages.count) generation={temperature=\(body.temperature.map { String(format: "%.2f", $0) } ?? "nil"), max_tokens=\(body.maxTokens.map(String.init) ?? "nil"), top_p=\(body.topP.map { String(format: "%.2f", $0) } ?? "nil")}"
            )
            var request = makeRequest(url: url, apiKey: apiKey)
            request.httpBody = try JSONEncoder().encode(body)
            return try await decodeResponse(for: request)
        case .ollamaChat(let url):
            let messages = body.messages.map { OllamaRequestMapper.Message(role: $0.role, content: $0.content) }
            let mapped = OllamaRequestMapper.mapChat(
                model: body.model,
                messages: messages,
                generation: generation
            )
            debugLog("request provider=localHTTP model=\(body.model) endpoint=\(url.absoluteString) \(mapped.1)")
            var request = makeRequest(url: url, apiKey: apiKey)
            request.httpBody = try JSONEncoder().encode(mapped.0)
            return try await decodeResponse(for: request)
        case .ollamaGenerate(let url):
            let messages = body.messages.map { OllamaRequestMapper.Message(role: $0.role, content: $0.content) }
            let mapped = OllamaRequestMapper.mapGenerate(
                model: body.model,
                messages: messages,
                instructions: body.systemPrompt,
                generation: generation
            )
            debugLog("request provider=localHTTP model=\(body.model) endpoint=\(url.absoluteString) \(mapped.1)")

            var request = makeRequest(url: url, apiKey: apiKey)
            request.httpBody = try JSONEncoder().encode(mapped.0)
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
        if let content = payload.message?.content?.trimmingCharacters(in: .whitespacesAndNewlines), !content.isEmpty {
            return content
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
        if normalizedPath == "api/chat" {
            return .ollamaChat(baseURL)
        }

        if normalizedPath.isEmpty {
            if baseURL.port == 11434 {
                return .ollamaChat(baseURL.appending(path: "api/chat"))
            }
            return .openAICompatible(baseURL.appending(path: "v1/chat/completions"))
        }

        return .openAICompatible(baseURL)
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
