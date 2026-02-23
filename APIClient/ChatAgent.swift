import Foundation

struct AgentResponse {
    let fullText: String
    let usageTokens: OpenAIResponse.Usage
    let modelId: String
}

final class ChatAgent {
    private enum Constants {
        static let maxHistoryMessages = 40
    }

    private(set) var chat: Chat

    private let store: any ChatStoreProtocol
    private let client: OpenAIClient
    private let apiKeyProvider: () -> String?

    var id: UUID { chat.id }
    var title: String { chat.title }
    var createdAt: Date { chat.createdAt }
    var updatedAt: Date { chat.updatedAt }
    var systemInstructions: String { chat.systemInstructions }
    var messages: [Message] { chat.messages }

    init(
        chat: Chat,
        store: any ChatStoreProtocol,
        client: OpenAIClient,
        apiKeyProvider: @escaping () -> String?
    ) {
        self.chat = chat
        self.store = store
        self.client = client
        self.apiKeyProvider = apiKeyProvider
    }

    func send(userText: String) async throws -> AgentResponse {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OpenAIClientError.requestFailed
        }

        let userMessage = Message(role: .user, content: trimmed)
        chat.messages.append(userMessage)
        updateTitleIfNeeded(from: trimmed)
        chat.updatedAt = Date()

        // Keep user message on failed API call (MVP behavior).
        try store.save(chat: chat)

        let payloadMessages = buildPayloadMessages()
        let payloadCharacters = payloadMessages.reduce(0) { $0 + $1.content.count }

        let selectedModel = OpenAIModel(rawValue: UserDefaults.standard.string(forKey: AISettingsKeys.model) ?? "") ?? .gpt52

        print("🧠 Agent model: \(selectedModel.rawValue)")
        if !chat.systemInstructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            print("🧠 Agent systemInstructions: \(chat.systemInstructions)")
        }
        print("🧠 Agent payload messages: \(payloadMessages.count), chars: \(payloadCharacters)")

        let apiKey = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !apiKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }

        let options = buildOptionsFromSettings()
        let response = try await client.sendConversation(
            messages: payloadMessages,
            apiKey: apiKey,
            model: selectedModel.rawValue,
            options: options
        )

        print("🧠 Agent usage input=\(response.usage.inputTokens) output=\(response.usage.outputTokens)")

        let assistantMessage = Message(role: .assistant, content: response.text)
        chat.messages.append(assistantMessage)
        chat.updatedAt = Date()
        try store.save(chat: chat)

        return AgentResponse(
            fullText: response.text,
            usageTokens: response.usage,
            modelId: selectedModel.rawValue
        )
    }

    private func buildPayloadMessages() -> [Message] {
        let trimmedInstructions = chat.systemInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let history = Array(chat.messages.suffix(Constants.maxHistoryMessages))

        if trimmedInstructions.isEmpty {
            return history
        }

        let systemMessage = Message(role: .system, content: trimmedInstructions)
        return [systemMessage] + history
    }

    private func updateTitleIfNeeded(from userText: String) {
        if chat.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chat.title == "New Chat" {
            let maxLength = 40
            let clean = userText.replacingOccurrences(of: "\n", with: " ")
            if clean.count <= maxLength {
                chat.title = clean
            } else {
                let index = clean.index(clean.startIndex, offsetBy: maxLength)
                chat.title = String(clean[..<index]) + "..."
            }
        }
    }

    private func buildOptionsFromSettings() -> Options {
        let maxTokens = AppSettings.maxOutputTokens()
        let stopMarker = AppSettings.stopMarker()
        let temperature = AppSettings.temperature()

        return Options(
            format: .plainText,
            maxOutputTokens: maxTokens,
            stopMarker: stopMarker,
            instructions: nil,
            temperature: temperature
        )
    }
}
