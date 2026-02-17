import Foundation

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var inputText: String = ""
    @Published var responseText: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    private let client: OpenAIClientProtocol
    private let keychain: KeychainManaging

    init(
        client: OpenAIClientProtocol = OpenAIClient(),
        keychain: KeychainManaging = KeychainManager()
    ) {
        self.client = client
        self.keychain = keychain
    }

    func send() async {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        guard let apiKey = keychain.readKey(), !apiKey.isEmpty else {
            errorMessage = "Missing API key. Please enter your API key in Settings."
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            // Build OpenAI options from settings.
            let options = buildOptionsFromSettings()
            let result = try await client.sendMessage(input: trimmed, apiKey: apiKey, options: options)
            responseText = result
        } catch let error as OpenAIClientError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "Something went wrong. Please try again."
        }

        isLoading = false
    }

    // MARK: - Helpers

    private func buildOptionsFromSettings() -> Options {
        let formatSetting = AppSettings.outputFormat()

        let format: Options.Format
        switch formatSetting {
        case .plainText:
            format = .plainText
        case .jsonSchema:
            // Fixed JSON schema for the challenge.
            let schema: JSONValue = .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object([
                    "answer": .object([
                        "type": .string("string")
                    ]),
                    "bullets": .object([
                        "type": .string("array"),
                        "items": .object([
                            "type": .string("string")
                        ])
                    ])
                ]),
                "required": .array([
                    .string("answer"),
                    .string("bullets")
                ])
            ])

            format = .jsonSchema(
                name: "challenge_response",
                schema: schema,
                strict: true
            )
        }

        let maxTokens = AppSettings.maxOutputTokens()
        let stopMarker = AppSettings.stopMarker()

        return Options(
            format: format,
            maxOutputTokens: maxTokens,
            stopMarker: stopMarker
        )
    }
}

