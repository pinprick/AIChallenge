import Foundation

enum LLMProviderKind: String, CaseIterable, Identifiable, Codable {
    case openAI
    case localHTTP

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openAI:
            return "OpenAI"
        case .localHTTP:
            return "Custom HTTP"
        }
    }
}

struct LLMCapabilities: Equatable {
    var supportsStructuredOutput: Bool
    var supportsToolCalling: Bool
    var supportsStreaming: Bool
    var supportsUsageReporting: Bool
    var supportsSystemPrompt: Bool
    var supportsRemoteTokenCounting: Bool
    var requiresAPIKey: Bool

    static let openAI = LLMCapabilities(
        supportsStructuredOutput: true,
        supportsToolCalling: true,
        supportsStreaming: false,
        supportsUsageReporting: true,
        supportsSystemPrompt: true,
        supportsRemoteTokenCounting: true,
        requiresAPIKey: true
    )

    static let localHTTP = LLMCapabilities(
        supportsStructuredOutput: false,
        supportsToolCalling: false,
        supportsStreaming: false,
        supportsUsageReporting: true,
        supportsSystemPrompt: true,
        supportsRemoteTokenCounting: false,
        requiresAPIKey: false
    )
}

struct LLMUsage: Codable, Equatable {
    let inputTokens: Int
    let outputTokens: Int
}

struct LLMToolDefinition: Encodable {
    let name: String
    let description: String?
    let parameters: RawJSONValue
}

struct LLMToolCall: Equatable {
    let callID: String
    let name: String
    let arguments: String
}

struct LLMResponse: Equatable {
    let text: String
    let usage: LLMUsage
}

struct LLMToolResponse: Equatable {
    let responseID: String
    let text: String
    let usage: LLMUsage
    let toolCalls: [LLMToolCall]
}

struct LLMToolOutput: Encodable, Equatable {
    let callID: String
    let output: String
}

struct LLMRequestMessage: Encodable {
    let role: String
    let content: String
}

enum LLMInput: Encodable {
    case text(String)
    case conversation([Message])
    case toolOutputs([LLMToolOutput])

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let value):
            try container.encode(value)
        case .conversation(let messages):
            try container.encode(messages)
        case .toolOutputs(let outputs):
            try container.encode(outputs)
        }
    }
}

struct LLMRequest {
    let model: String
    let input: LLMInput
    let apiKey: String?
    let options: Options
}

struct LLMToolRequest {
    let model: String
    let input: LLMInput
    let previousResponseID: String?
    let apiKey: String?
    let options: Options
    let tools: [LLMToolDefinition]
}

struct LLMTokenCountRequest {
    let model: String
    let input: LLMInput
    let instructions: String?
    let apiKey: String?
}

struct LLMEndpointConfiguration: Equatable {
    let providerKind: LLMProviderKind
    let model: String
    let baseURL: URL?
    let apiKey: String?
    let timeout: TimeInterval

    init(
        providerKind: LLMProviderKind,
        model: String,
        baseURL: URL? = nil,
        apiKey: String? = nil,
        timeout: TimeInterval = 60
    ) {
        self.providerKind = providerKind
        self.model = model
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.timeout = timeout
    }
}

protocol LLMClient {
    var capabilities: LLMCapabilities { get }

    func send(request: LLMRequest) async throws -> LLMResponse
    func sendTools(request: LLMToolRequest) async throws -> LLMToolResponse
    func countInputTokens(request: LLMTokenCountRequest) async throws -> Int
}

extension LLMClient {
    func sendMessage(input: String, apiKey: String?, options: Options = .init()) async throws -> String {
        let response = try await send(
            request: LLMRequest(
                model: AppSettings.activeLLMModel(),
                input: .text(input),
                apiKey: apiKey,
                options: options
            )
        )
        return response.text
    }

    func sendConversation(
        messages: [Message],
        apiKey: String?,
        model: String,
        options: Options = .init()
    ) async throws -> LLMResponse {
        try await send(
            request: LLMRequest(
                model: model,
                input: .conversation(messages),
                apiKey: apiKey,
                options: options
            )
        )
    }

    func sendToolConversation(
        input: LLMInput,
        previousResponseID: String? = nil,
        apiKey: String?,
        model: String,
        options: Options = .init(),
        tools: [LLMToolDefinition]
    ) async throws -> LLMToolResponse {
        try await sendTools(
            request: LLMToolRequest(
                model: model,
                input: input,
                previousResponseID: previousResponseID,
                apiKey: apiKey,
                options: options,
                tools: tools
            )
        )
    }
}

struct LLMClientFactory {
    var session: URLSession = .shared

    func makeClient(configuration: LLMEndpointConfiguration) -> any LLMClient {
        switch configuration.providerKind {
        case .openAI:
            return OpenAIClient(session: session)
        case .localHTTP:
            return LocalLLMClient(configuration: configuration, session: session)
        }
    }
}

final class AppLLMClient: LLMClient {
    private let configurationProvider: () -> LLMEndpointConfiguration
    private let factory: LLMClientFactory

    init(
        configurationProvider: @escaping () -> LLMEndpointConfiguration = {
            AppSettings.activeLLMConfiguration(apiKey: KeychainManager().readKey())
        },
        factory: LLMClientFactory = LLMClientFactory()
    ) {
        self.configurationProvider = configurationProvider
        self.factory = factory
    }

    var capabilities: LLMCapabilities {
        resolvedClient().capabilities
    }

    func send(request: LLMRequest) async throws -> LLMResponse {
        let configuration = configurationProvider()
        let client = factory.makeClient(configuration: configuration)
        debugLog(
            "send provider=\(configuration.providerKind.rawValue) service=\(serviceName(for: configuration.providerKind)) model=\(request.model.isEmpty ? configuration.model : request.model) endpoint=\(endpointDescription(for: configuration)) generation={\(generationSummary(for: request.options.generation))}"
        )
        let resolvedRequest = LLMRequest(
            model: request.model.isEmpty ? configuration.model : request.model,
            input: request.input,
            apiKey: request.apiKey ?? configuration.apiKey,
            options: request.options
        )
        return try await client.send(request: resolvedRequest)
    }

    func sendTools(request: LLMToolRequest) async throws -> LLMToolResponse {
        let configuration = configurationProvider()
        let client = factory.makeClient(configuration: configuration)
        debugLog(
            "send_tools provider=\(configuration.providerKind.rawValue) service=\(serviceName(for: configuration.providerKind)) model=\(request.model.isEmpty ? configuration.model : request.model) endpoint=\(endpointDescription(for: configuration)) generation={\(generationSummary(for: request.options.generation))}"
        )
        let resolvedRequest = LLMToolRequest(
            model: request.model.isEmpty ? configuration.model : request.model,
            input: request.input,
            previousResponseID: request.previousResponseID,
            apiKey: request.apiKey ?? configuration.apiKey,
            options: request.options,
            tools: request.tools
        )
        return try await client.sendTools(request: resolvedRequest)
    }

    func countInputTokens(request: LLMTokenCountRequest) async throws -> Int {
        let configuration = configurationProvider()
        let client = factory.makeClient(configuration: configuration)
        debugLog(
            "count_tokens provider=\(configuration.providerKind.rawValue) service=\(serviceName(for: configuration.providerKind)) model=\(request.model.isEmpty ? configuration.model : request.model) endpoint=\(endpointDescription(for: configuration))"
        )
        let resolvedRequest = LLMTokenCountRequest(
            model: request.model.isEmpty ? configuration.model : request.model,
            input: request.input,
            instructions: request.instructions,
            apiKey: request.apiKey ?? configuration.apiKey
        )
        return try await client.countInputTokens(request: resolvedRequest)
    }

    private func resolvedClient() -> any LLMClient {
        factory.makeClient(configuration: configurationProvider())
    }

    private func serviceName(for provider: LLMProviderKind) -> String {
        switch provider {
        case .openAI:
            return "OpenAIClient"
        case .localHTTP:
            return "LocalLLMClient"
        }
    }

    private func endpointDescription(for configuration: LLMEndpointConfiguration) -> String {
        switch configuration.providerKind {
        case .openAI:
            return "https://api.openai.com/v1/responses"
        case .localHTTP:
            return configuration.baseURL?.absoluteString ?? "<invalid local endpoint>"
        }
    }

    private func debugLog(_ message: String) {
        guard AppSettings.verboseLogging() else { return }
        print("🧠 AppLLMClient \(message)")
    }

    private func generationSummary(for generation: LLMGenerationConfig) -> String {
        let pairs = generation.summaryPairs().map { "\($0)=\($1)" }
        return pairs.isEmpty ? "none" : pairs.joined(separator: ", ")
    }
}

enum LLMRequestSerializer {
    static func messages(from messages: [Message]) -> [LLMRequestMessage] {
        messages.map { message in
            LLMRequestMessage(role: message.role.rawValue, content: message.content)
        }
    }
}
