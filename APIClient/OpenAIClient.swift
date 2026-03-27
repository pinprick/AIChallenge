import Foundation

enum OpenAIClientError: Error {
    case invalidURL
    case missingAPIKey
    case requestFailed
    case decodingFailed
    case missingOutput
    case apiError(String)
}

extension OpenAIClientError {
    var userMessage: String {
        switch self {
        case .invalidURL:
            return "Invalid API URL."
        case .missingAPIKey:
            return "Missing API key. Please enter your API key in Settings."
        case .requestFailed:
            return "Network request failed. Check your internet connection and try again."
        case .decodingFailed:
            return "Failed to decode server response."
        case .missingOutput:
            return "Response did not contain any assistant text."
        case .apiError(let message):
            return "API error: \(message)"
        }
    }
}

struct Options {
    enum Format {
        case plainText
        /// Strict JSON output via JSON Schema (Structured Outputs)
        case jsonSchema(name: String, schema: JSONValue, strict: Bool = true)
    }

    var format: Format = .plainText
    var generation: LLMGenerationConfig

    /// Hard token budget for output (+ reasoning tokens for some models)
    var maxOutputTokens: Int? {
        get { generation.maxTokens }
        set { generation.maxTokens = newValue }
    }

    /// “Stop sequence” emulation for Responses API:
    /// we instruct the model to end with this marker and then trim it client-side.
    var stopMarker: String? = nil

    /// High-level instructions sent with the request.
    /// Derived from `AppSettings.InstructionPreset`.
    var instructions: String? = nil

    /// Temperature for sampling (0.0 to 2.0).
    var temperature: Double? {
        get { generation.temperature }
        set { generation.temperature = newValue }
    }

    var topK: Int? {
        get { generation.topK }
        set { generation.topK = newValue }
    }

    var topP: Double? {
        get { generation.topP }
        set { generation.topP = newValue }
    }

    var repeatPenalty: Double? {
        get { generation.repeatPenalty }
        set { generation.repeatPenalty = newValue }
    }

    var contextWindow: Int? {
        get { generation.contextWindow }
        set { generation.contextWindow = newValue }
    }

    init(format: Format = .plainText,
         maxOutputTokens: Int? = nil,
         stopMarker: String? = nil,
         instructions: String? = nil,
         temperature: Double? = nil,
         topK: Int? = nil,
         topP: Double? = nil,
         repeatPenalty: Double? = nil,
         contextWindow: Int? = nil,
         generation: LLMGenerationConfig? = nil) {
        self.format = format
        self.stopMarker = stopMarker
        self.instructions = instructions
        self.generation = generation ?? LLMGenerationConfig(
            temperature: temperature,
            maxTokens: maxOutputTokens,
            topK: topK,
            topP: topP,
            repeatPenalty: repeatPenalty,
            contextWindow: contextWindow
        )
    }
}

struct OpenAIRequestMapper {
    struct TextConfig: Encodable {
        let format: TextFormat?
    }

    struct TextFormat: Encodable {
        let type: String
        let name: String?
        let schema: JSONValue?
        let strict: Bool?

        static func plainText() -> TextFormat {
            TextFormat(type: "text", name: nil, schema: nil, strict: nil)
        }

        static func jsonSchema(name: String, schema: JSONValue, strict: Bool) -> TextFormat {
            TextFormat(type: "json_schema", name: name, schema: schema, strict: strict)
        }
    }

    struct OpenAIRequestBody: Encodable {
        let model: String
        let input: OpenAIResponsesInput
        let previousResponseID: String?
        let instructions: String?
        let temperature: Double?
        let topP: Double?
        let maxOutputTokens: Int?
        let text: TextConfig?
        let tools: [OpenAIFunctionToolDefinition]?
        let parallelToolCalls: Bool?

        enum CodingKeys: String, CodingKey {
            case model
            case input
            case previousResponseID = "previous_response_id"
            case instructions
            case temperature
            case topP = "top_p"
            case maxOutputTokens = "max_output_tokens"
            case text
            case tools
            case parallelToolCalls = "parallel_tool_calls"
        }
    }

    struct MappedRequest {
        let body: OpenAIRequestBody
        let summary: String
    }

    static func map(
        model: String,
        input: OpenAIResponsesInput,
        previousResponseID: String?,
        options: Options,
        tools: [OpenAIFunctionToolDefinition]
    ) -> MappedRequest {
        let finalInput = applyStopMarker(options.stopMarker, to: input)

        let textConfig: TextConfig?
        switch options.format {
        case .plainText:
            textConfig = TextConfig(format: .plainText())
        case .jsonSchema(let name, let schema, let strict):
            textConfig = TextConfig(format: .jsonSchema(name: name, schema: schema, strict: strict))
        }

        let body = OpenAIRequestBody(
            model: model,
            input: finalInput,
            previousResponseID: previousResponseID,
            instructions: options.instructions,
            temperature: options.temperature,
            topP: options.topP,
            maxOutputTokens: options.maxOutputTokens,
            text: textConfig,
            tools: tools.isEmpty ? nil : tools,
            parallelToolCalls: tools.isEmpty ? nil : false
        )

        let summary = makeSummary(
            input: finalInput,
            instructions: options.instructions,
            generation: options.generation,
            toolsCount: tools.count
        )

        return MappedRequest(body: body, summary: summary)
    }

    private static func applyStopMarker(_ marker: String?, to input: OpenAIResponsesInput) -> OpenAIResponsesInput {
        guard let marker, !marker.isEmpty else { return input }

        switch input {
        case .text(let text):
            return .text(text + "\n\nВАЖНО: закончи ответ ровно строкой: \(marker)")
        case .conversation(var messages):
            if let last = messages.last {
                let adjustedLast = OpenAIAPIInputMessage(
                    role: last.role,
                    content: [OpenAIAPIInputContent(
                        type: "input_text",
                        text: "\(last.content.first?.text ?? "")\n\nВАЖНО: закончи ответ ровно строкой: \(marker)"
                    )]
                )
                messages[messages.count - 1] = adjustedLast
            }
            return .conversation(messages)
        case .items(let items):
            return .items(items)
        }
    }

    private static func makeSummary(
        input: OpenAIResponsesInput,
        instructions: String?,
        generation: LLMGenerationConfig,
        toolsCount: Int
    ) -> String {
        let rolesSummary: String = {
            switch input {
            case .text:
                return "text_input"
            case .conversation(let messages):
                let roles = messages.map(\.role).joined(separator: ",")
                return "messages=\(messages.count) roles=[\(roles)]"
            case .items(let items):
                return "items=\(items.count)"
            }
        }()

        let params = generation.summaryPairs()
            .filter { pair in
                pair.0 == "temperature" || pair.0 == "maxTokens" || pair.0 == "topP"
            }
            .map { "\($0)=\($1)" }
            .joined(separator: ", ")

        let instructionsFlag = instructions?.isEmpty == false ? "instructions=yes" : "instructions=no"
        return [rolesSummary, instructionsFlag, "tools=\(toolsCount)", params.isEmpty ? "generation=none" : "generation={\(params)}"]
            .joined(separator: " ")
    }
}

struct OpenAIAPIInputMessage: Encodable {
    let role: String
    let content: [OpenAIAPIInputContent]
}

struct OpenAIAPIInputContent: Encodable {
    let type: String
    let text: String
}

enum OpenAIResponsesInput: Encodable {
    case text(String)
    case conversation([OpenAIAPIInputMessage])
    case items([OpenAIInputItem])

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let value):
            try container.encode(value)
        case .conversation(let messages):
            try container.encode(messages)
        case .items(let items):
            try container.encode(items)
        }
    }
}

enum OpenAIInputItem: Encodable {
    case functionCallOutput(callID: String, output: String)

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)

        switch self {
        case .functionCallOutput(let callID, let output):
            try container.encode("function_call_output", forKey: DynamicCodingKey("type"))
            try container.encode(callID, forKey: DynamicCodingKey("call_id"))
            try container.encode(output, forKey: DynamicCodingKey("output"))
        }
    }
}

struct OpenAIFunctionToolDefinition: Encodable {
    let type: String = "function"
    let name: String
    let description: String?
    let parameters: RawJSONValue
}

enum JSONValue: Encodable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .object(let dict):
            try container.encode(dict)
        case .array(let arr):
            try container.encode(arr)
        case .string(let s):
            try container.encode(s)
        case .number(let n):
            try container.encode(n)
        case .bool(let b):
            try container.encode(b)
        case .null:
            try container.encodeNil()
        }
    }
}

struct OpenAIResponse {
    struct Usage: Equatable {
        let inputTokens: Int
        let outputTokens: Int
    }

    let text: String
    let usage: Usage
}

struct OpenAIClient: LLMClient {
    struct FunctionToolCall {
        let callID: String
        let name: String
        let arguments: String
    }

    struct ToolEnabledResponse {
        let responseID: String
        let text: String
        let usage: OpenAIResponse.Usage
        let toolCalls: [FunctionToolCall]
    }

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    var capabilities: LLMCapabilities { .openAI }

    private struct InputTokensRequest: Encodable {
        let model: String
        let input: OpenAIResponsesInput
        let instructions: String?
    }

    private struct APIResponsePayload: Decodable {
        struct OutputItem: Decodable {
            struct Content: Decodable {
                let type: String?
                let text: String?
            }

            let id: String?
            let type: String
            let role: String?
            let name: String?
            let arguments: String?
            let callID: String?
            let content: [Content]?

            enum CodingKeys: String, CodingKey {
                case id
                case type
                case role
                case name
                case arguments
                case callID = "call_id"
                case content
            }
        }

        struct Output: Decodable {
            struct Content: Decodable {
                let text: String?
            }
            let content: [Content]?
        }

        struct Usage: Decodable {
            let inputTokens: Int?
            let outputTokens: Int?

            enum CodingKeys: String, CodingKey {
                case inputTokens = "input_tokens"
                case outputTokens = "output_tokens"
            }
        }

        let id: String?
        let output: [Output]
        let outputItems: [OutputItem]
        let usage: Usage?

        enum CodingKeys: String, CodingKey {
            case id
            case output
            case usage
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decodeIfPresent(String.self, forKey: .id)
            output = (try? container.decode([Output].self, forKey: .output)) ?? []
            outputItems = (try? container.decode([OutputItem].self, forKey: .output)) ?? []
            usage = try container.decodeIfPresent(Usage.self, forKey: .usage)
        }
    }

    private struct OpenAIErrorResponse: Decodable {
        struct APIError: Decodable {
            let message: String
        }
        let error: APIError
    }

    private struct InputTokensResponse: Decodable {
        let inputTokens: Int?
        let usage: APIResponsePayload.Usage?

        enum CodingKeys: String, CodingKey {
            case inputTokens = "input_tokens"
            case usage
        }
    }

    private var selectedModel: OpenAIModel {
        let rawValue = AppSettings.model(for: .openAI)
        return OpenAIModel(rawValue: rawValue) ?? .gpt52
    }

    private var selectedModelId: String {
        selectedModel.rawValue
    }

    func send(prompt: String, model: String) async throws -> OpenAIResponse {
        let keychain = KeychainManager()
        guard let apiKey = keychain.readKey(), !apiKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }
        return try await sendRequest(
            input: .text(prompt),
            apiKey: apiKey,
            modelId: model,
            options: .init()
        )
    }

    func sendConversation(messages: [Message], apiKey: String?, model: String, options: Options = .init()) async throws -> OpenAIResponse {
        let apiMessages = Self.makeAPIInputMessages(from: messages)

        return try await sendRequest(
            input: .conversation(apiMessages),
            apiKey: try requireAPIKey(apiKey),
            modelId: model,
            options: options
        )
    }

    private func sendToolConversation(
        input: OpenAIResponsesInput,
        previousResponseID: String? = nil,
        apiKey: String?,
        model: String,
        options: Options = .init(),
        tools: [OpenAIFunctionToolDefinition]
    ) async throws -> ToolEnabledResponse {
        let payload = try await sendRequest(
            input: input,
            previousResponseID: previousResponseID,
            apiKey: try requireAPIKey(apiKey),
            modelId: model,
            options: options,
            tools: tools
        )

        let messageTexts: [String] = payload.outputItems.flatMap { item in
            (item.content ?? []).compactMap { $0.text }
        }

        let toolCalls = payload.outputItems.compactMap { item -> FunctionToolCall? in
            guard item.type == "function_call",
                  let callID = item.callID,
                  let name = item.name,
                  let arguments = item.arguments else {
                return nil
            }
            return FunctionToolCall(callID: callID, name: name, arguments: arguments)
        }

        let text = messageTexts.joined(separator: "\n\n")
        let usage = OpenAIResponse.Usage(
            inputTokens: payload.usage?.inputTokens ?? 0,
            outputTokens: payload.usage?.outputTokens ?? 0
        )

        if text.isEmpty && toolCalls.isEmpty {
            throw OpenAIClientError.missingOutput
        }

        return ToolEnabledResponse(
            responseID: payload.id ?? UUID().uuidString,
            text: text,
            usage: usage,
            toolCalls: toolCalls
        )
    }

    private func countInputTokens(
        model: String,
        input: OpenAIResponsesInput,
        instructions: String?,
        apiKey: String?
    ) async throws -> Int {
        guard let url = URL(string: "https://api.openai.com/v1/responses/input_tokens") else {
            throw OpenAIClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(try requireAPIKey(apiKey))", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = InputTokensRequest(
            model: model,
            input: input,
            instructions: instructions
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)

        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            if let apiError = try? JSONDecoder().decode(OpenAIErrorResponse.self, from: data) {
                throw OpenAIClientError.apiError(apiError.error.message)
            }
            throw OpenAIClientError.requestFailed
        }

        let decoded = try JSONDecoder().decode(InputTokensResponse.self, from: data)
        if let direct = decoded.inputTokens {
            return direct
        }
        if let usageTokens = decoded.usage?.inputTokens {
            return usageTokens
        }
        throw OpenAIClientError.decodingFailed
    }

    func sendMessage(input: String, apiKey: String?, options: Options = .init()) async throws -> String {
        let response = try await sendRequest(
            input: .text(input),
            apiKey: try requireAPIKey(apiKey),
            modelId: selectedModelId,
            options: options
        )
        return response.text
    }

    func send(request: LLMRequest) async throws -> LLMResponse {
        let response: OpenAIResponse

        switch request.input {
        case .text(let text):
            response = try await sendRequest(
                input: .text(text),
                apiKey: try requireAPIKey(request.apiKey),
                modelId: request.model,
                options: request.options
            )
        case .conversation(let messages):
            response = try await sendConversation(
                messages: messages,
                apiKey: request.apiKey,
                model: request.model,
                options: request.options
            )
        case .toolOutputs(let outputs):
            response = try await sendRequest(
                input: .items(outputs.map { .functionCallOutput(callID: $0.callID, output: $0.output) }),
                apiKey: try requireAPIKey(request.apiKey),
                modelId: request.model,
                options: request.options
            )
        }

        return LLMResponse(
            text: response.text,
            usage: LLMUsage(inputTokens: response.usage.inputTokens, outputTokens: response.usage.outputTokens)
        )
    }

    func sendTools(request: LLMToolRequest) async throws -> LLMToolResponse {
        let input: OpenAIResponsesInput
        switch request.input {
        case .text(let text):
            input = .text(text)
        case .conversation(let messages):
            input = .conversation(Self.makeAPIInputMessages(from: messages))
        case .toolOutputs(let outputs):
            input = .items(outputs.map { .functionCallOutput(callID: $0.callID, output: $0.output) })
        }

        let response = try await sendToolConversation(
            input: input,
            previousResponseID: request.previousResponseID,
            apiKey: request.apiKey,
            model: request.model,
            options: request.options,
            tools: request.tools.map {
                OpenAIFunctionToolDefinition(
                    name: $0.name,
                    description: $0.description,
                    parameters: $0.parameters
                )
            }
        )

        return LLMToolResponse(
            responseID: response.responseID,
            text: response.text,
            usage: LLMUsage(inputTokens: response.usage.inputTokens, outputTokens: response.usage.outputTokens),
            toolCalls: response.toolCalls.map {
                LLMToolCall(callID: $0.callID, name: $0.name, arguments: $0.arguments)
            }
        )
    }

    func countInputTokens(request: LLMTokenCountRequest) async throws -> Int {
        try await countInputTokens(
            model: request.model,
            input: makeResponsesInput(from: request.input),
            instructions: request.instructions,
            apiKey: request.apiKey
        )
    }

    private func sendRequest(input: OpenAIResponsesInput, apiKey: String, modelId: String, options: Options) async throws -> OpenAIResponse {
        let payload = try await sendRequest(
            input: input,
            previousResponseID: nil,
            apiKey: apiKey,
            modelId: modelId,
            options: options,
            tools: []
        )

        let texts = extractMessageTexts(from: payload)

        guard !texts.isEmpty else {
            throw OpenAIClientError.missingOutput
        }

        let usage = OpenAIResponse.Usage(
            inputTokens: payload.usage?.inputTokens ?? 0,
            outputTokens: payload.usage?.outputTokens ?? 0
        )

        return OpenAIResponse(
            text: texts.joined(separator: "\n\n"),
            usage: usage
        )
    }

    private func extractMessageTexts(from payload: APIResponsePayload) -> [String] {
        let itemTexts = payload.outputItems.flatMap { item in
            (item.content ?? []).compactMap { content -> String? in
                guard let text = content.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !text.isEmpty else {
                    return nil
                }
                return text
            }
        }
        if !itemTexts.isEmpty {
            return itemTexts
        }

        return payload.output.flatMap { output in
            (output.content ?? []).compactMap { content -> String? in
                guard let text = content.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !text.isEmpty else {
                    return nil
                }
                return text
            }
        }
    }

    private func sendRequest(
        input: OpenAIResponsesInput,
        previousResponseID: String?,
        apiKey: String,
        modelId: String,
        options: Options,
        tools: [OpenAIFunctionToolDefinition]
    ) async throws -> APIResponsePayload {
        guard let url = URL(string: "https://api.openai.com/v1/responses") else {
            throw OpenAIClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let modelDisplayName = OpenAIModel(rawValue: modelId)?.displayName ?? modelId
        let mapped = OpenAIRequestMapper.map(
            model: modelId,
            input: input,
            previousResponseID: previousResponseID,
            options: options,
            tools: tools
        )
        debugLog(
            "request model=\(modelId) (\(modelDisplayName)) endpoint=https://api.openai.com/v1/responses schema=openai.responses \(mapped.summary)"
        )
        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(mapped.body)

        let (data, response) = try await session.data(for: request)

        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            if let apiError = try? JSONDecoder().decode(OpenAIErrorResponse.self, from: data) {
                throw OpenAIClientError.apiError(apiError.error.message)
            } else {
                throw OpenAIClientError.requestFailed
            }
        }

        return try JSONDecoder().decode(APIResponsePayload.self, from: data)
    }

    private func debugLog(_ message: String) {
        guard AppSettings.verboseLogging() else { return }
        print("🧠 OpenAI \(message)")
    }

    static func makeAPIInputMessages(from messages: [Message]) -> [OpenAIAPIInputMessage] {
        messages.map { message in
            let contentType: String
            switch message.role {
            case .assistant:
                contentType = "output_text"
            case .system, .user:
                contentType = "input_text"
            }

            return OpenAIAPIInputMessage(
                role: message.role.rawValue,
                content: [OpenAIAPIInputContent(type: contentType, text: message.content)]
            )
        }
    }

    private func requireAPIKey(_ apiKey: String?) throws -> String {
        let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { throw OpenAIClientError.missingAPIKey }
        return trimmed
    }

    private func makeResponsesInput(from input: LLMInput) -> OpenAIResponsesInput {
        switch input {
        case .text(let text):
            return .text(text)
        case .conversation(let messages):
            return .conversation(Self.makeAPIInputMessages(from: messages))
        case .toolOutputs(let outputs):
            return .items(outputs.map { .functionCallOutput(callID: $0.callID, output: $0.output) })
        }
    }
}

private struct DynamicCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(_ stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(stringValue: String) {
        self.init(stringValue)
    }

    init?(intValue: Int) {
        self.stringValue = "\(intValue)"
        self.intValue = intValue
    }
}
