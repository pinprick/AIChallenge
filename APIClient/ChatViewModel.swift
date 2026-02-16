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
            let result = try await client.sendMessage(input: trimmed, apiKey: apiKey)
            responseText = result
        } catch let error as OpenAIClientError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "Something went wrong. Please try again."
        }

        isLoading = false
    }
}