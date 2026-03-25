import Foundation

@MainActor
final class ChatViewModel: ObservableObject {
    @Published var inputText: String = ""
    @Published var responseText: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil

    private let client: any LLMClient
    private let keychain: KeychainManaging

    init(
        client: any LLMClient = AppLLMClient(),
        keychain: KeychainManaging = KeychainManager()
    ) {
        self.client = client
        self.keychain = keychain
    }

    func send() async {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let apiKey = keychain.readKey()
        if client.capabilities.requiresAPIKey,
           (apiKey?.isEmpty ?? true) {
            errorMessage = "Missing API key. Please enter your API key in Settings."
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            // Resolve instruction preset from settings.
            let preset = AppSettings.instructionPreset()
            let instructions = preset.instructionsString

            // Resolve temperature from settings.
            let temperature = AppSettings.temperature()

            // Log request details for debugging.
            print("USER PROMPT: \(trimmed)")
            print("INSTRUCTIONS PRESET: \(preset.title)")
            if let instructions {
                print("INSTRUCTIONS: \(instructions)")
                let effective = instructions + "\n\n" + trimmed
                print("EFFECTIVE REQUEST: \(effective)")
            } else {
                print("INSTRUCTIONS: NONE")
                print("EFFECTIVE REQUEST: \(trimmed)")
            }
            print("TEMPERATURE: \(temperature)")

            // Build OpenAI options from settings.
            let options = buildOptionsFromSettings(instructions: instructions, temperature: temperature)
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

    private func buildOptionsFromSettings(instructions: String?, temperature: Double) -> Options {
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
            stopMarker: stopMarker,
            instructions: instructions,
            temperature: temperature
        )
    }
}
