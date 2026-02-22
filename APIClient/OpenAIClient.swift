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

struct OpenAIClient: OpenAIClientProtocol {

    private struct OpenAIRequest: Encodable {
        let model: String
        let input: String
        let instructions: String?
        let temperature: Double?
        let maxOutputTokens: Int?
        let text: TextConfig?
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

    private struct OpenAIResponse: Decodable {
        struct Output: Decodable {
            struct Content: Decodable {
                let text: String
            }
            let content: [Content]
        }

        let output: [Output]
    }

    private struct OpenAIErrorResponse: Decodable {
        struct APIError: Decodable {
            let message: String
        }
        let error: APIError
    }

    private var selectedModel: OpenAIModel {
        let rawValue = UserDefaults.standard.string(forKey: AISettingsKeys.model) ?? ""
        return OpenAIModel(rawValue: rawValue) ?? .gpt52
    }

    private var selectedModelId: String {
        selectedModel.rawValue
    }

    func sendMessage(input: String, apiKey: String, options: Options = .init()) async throws -> String {
        guard let url = URL(string: "https://api.openai.com/v1/responses") else {
            throw OpenAIClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var finalInput = input
        if let marker = options.stopMarker, !marker.isEmpty {
            finalInput += "\n\nВАЖНО: закончи ответ ровно строкой: \(marker)"
        }

        let textConfig: TextConfig?
        switch options.format {
        case .plainText:
            textConfig = TextConfig(format: .plainText())

        case .jsonSchema(let name, let schema, let strict):
            let format = TextFormat.jsonSchema(name: name, schema: schema, strict: strict)
            textConfig = TextConfig(format: format)
        }

        print("🧠 OpenAI model: \(selectedModelId) (\(selectedModel.displayName))")

        let body = OpenAIRequest(
            model: selectedModelId,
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

        let decoded = try JSONDecoder().decode(OpenAIResponse.self, from: data)

        let texts: [String] = decoded.output.flatMap { output in
            output.content.map { $0.text }
        }

        guard !texts.isEmpty else {
            throw OpenAIClientError.missingOutput
        }

        return texts.joined(separator: "\n\n")
    }
}
