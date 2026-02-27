import Foundation

protocol OpenAIClientProtocol {
    func sendMessage(input: String, apiKey: String, options: Options) async throws -> String
}

extension OpenAIClientProtocol {
    
    func sendMessage(input: String, apiKey: String) async throws -> String {
        return try await sendMessage(input: input, apiKey: apiKey, options: .init())
    }
}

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

    /// Hard token budget for output (+ reasoning tokens for some models)
    var maxOutputTokens: Int? = nil

    /// “Stop sequence” emulation for Responses API:
    /// we instruct the model to end with this marker and then trim it client-side.
    var stopMarker: String? = nil

    /// High-level instructions sent with the request.
    /// Derived from `AppSettings.InstructionPreset`.
    var instructions: String? = nil

    /// Temperature for sampling (0.0 to 2.0).
    var temperature: Double? = nil

    init(format: Format = .plainText,
         maxOutputTokens: Int? = nil,
         stopMarker: String? = nil,
         instructions: String? = nil,
         temperature: Double? = nil) {
        self.format = format
        self.maxOutputTokens = maxOutputTokens
        self.stopMarker = stopMarker
        self.instructions = instructions
        self.temperature = temperature
    }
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
    struct Usage {
        let inputTokens: Int
        let outputTokens: Int
    }

    let text: String
    let usage: Usage
}

struct OpenAIClient: OpenAIClientProtocol {

    enum ResponsesInput: Encodable {
        case text(String)
        case conversation([APIInputMessage])

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .text(let value):
                try container.encode(value)
            case .conversation(let messages):
                try container.encode(messages)
            }
        }
    }

    struct APIInputMessage: Encodable {
        let role: String
        let content: [APIInputContent]
    }

    struct APIInputContent: Encodable {
        let type: String
        let text: String
    }

    private struct OpenAIRequest: Encodable {
        let model: String
        let input: ResponsesInput
        let instructions: String?
        let temperature: Double?
        let maxOutputTokens: Int?
        let text: TextConfig?

        enum CodingKeys: String, CodingKey {
            case model
            case input
            case instructions
            case temperature
            case maxOutputTokens = "max_output_tokens"
            case text
        }
    }

    private struct InputTokensRequest: Encodable {
        let model: String
        let input: ResponsesInput
        let instructions: String?
    }

    private struct TextConfig: Encodable {
        let format: TextFormat?
    }

    private struct TextFormat: Encodable {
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

    private struct APIResponsePayload: Decodable {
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

        let output: [Output]
        let usage: Usage?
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
        let rawValue = UserDefaults.standard.string(forKey: AISettingsKeys.model) ?? ""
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

    func sendConversation(messages: [Message], apiKey: String, model: String, options: Options = .init()) async throws -> OpenAIResponse {
        let apiMessages = Self.makeAPIInputMessages(from: messages)

        return try await sendRequest(
            input: .conversation(apiMessages),
            apiKey: apiKey,
            modelId: model,
            options: options
        )
    }

    func countInputTokens(
        model: String,
        input: ResponsesInput,
        instructions: String?,
        apiKey: String
    ) async throws -> Int {
        guard let url = URL(string: "https://api.openai.com/v1/responses/input_tokens") else {
            throw OpenAIClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = InputTokensRequest(
            model: model,
            input: input,
            instructions: instructions
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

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

    func sendMessage(input: String, apiKey: String, options: Options = .init()) async throws -> String {
        let response = try await sendRequest(
            input: .text(input),
            apiKey: apiKey,
            modelId: selectedModelId,
            options: options
        )
        return response.text
    }

    private func sendRequest(input: ResponsesInput, apiKey: String, modelId: String, options: Options) async throws -> OpenAIResponse {
        guard let url = URL(string: "https://api.openai.com/v1/responses") else {
            throw OpenAIClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let finalInput: ResponsesInput
        if let marker = options.stopMarker, !marker.isEmpty {
            switch input {
            case .text(let text):
                finalInput = .text(text + "\n\nВАЖНО: закончи ответ ровно строкой: \(marker)")
            case .conversation(var messages):
                if let last = messages.last {
                    let adjustedLast = APIInputMessage(
                        role: last.role,
                        content: [APIInputContent(type: "input_text", text: "\(last.content.first?.text ?? "")\n\nВАЖНО: закончи ответ ровно строкой: \(marker)")]
                    )
                    messages[messages.count - 1] = adjustedLast
                }
                finalInput = .conversation(messages)
            }
        } else {
            finalInput = input
        }

        let textConfig: TextConfig?
        switch options.format {
        case .plainText:
            textConfig = TextConfig(format: .plainText())

        case .jsonSchema(let name, let schema, let strict):
            let format = TextFormat.jsonSchema(name: name, schema: schema, strict: strict)
            textConfig = TextConfig(format: format)
        }

        let modelDisplayName = OpenAIModel(rawValue: modelId)?.displayName ?? modelId
        print("🧠 OpenAI model: \(modelId) (\(modelDisplayName))")

        let body = OpenAIRequest(
            model: modelId,
            input: finalInput,
            instructions: options.instructions,
            temperature: options.temperature,
            maxOutputTokens: options.maxOutputTokens,
            text: textConfig
        )
        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            if let apiError = try? JSONDecoder().decode(OpenAIErrorResponse.self, from: data) {
                throw OpenAIClientError.apiError(apiError.error.message)
            } else {
                throw OpenAIClientError.requestFailed
            }
        }

        let decoded = try JSONDecoder().decode(APIResponsePayload.self, from: data)

        let texts: [String] = decoded.output.flatMap { output in
            (output.content ?? []).compactMap { $0.text }
        }

        guard !texts.isEmpty else {
            throw OpenAIClientError.missingOutput
        }

        let usage = OpenAIResponse.Usage(
            inputTokens: decoded.usage?.inputTokens ?? 0,
            outputTokens: decoded.usage?.outputTokens ?? 0
        )

        return OpenAIResponse(
            text: texts.joined(separator: "\n\n"),
            usage: usage
        )
    }

    static func makeAPIInputMessages(from messages: [Message]) -> [APIInputMessage] {
        messages.map { message in
            let contentType: String
            switch message.role {
            case .assistant:
                contentType = "output_text"
            case .system, .user:
                contentType = "input_text"
            }

            return APIInputMessage(
                role: message.role.rawValue,
                content: [APIInputContent(type: contentType, text: message.content)]
            )
        }
    }
}
