import Foundation

@MainActor
final class SupportChatViewModel: ObservableObject {
    @Published var userId: String = "u1"
    @Published var ticketId: String = "t1"
    @Published var question: String = "Почему не работает авторизация?"
    @Published var messages: [SupportChatMessage] = []
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    private let service: SupportAssistantService
    private let keychain: KeychainManaging

    init(
        service: SupportAssistantService = SupportAssistantService(),
        keychain: KeychainManaging = KeychainManager()
    ) {
        self.service = service
        self.keychain = keychain
    }

    func send() async {
        let request = SupportRequest(userId: userId, ticketId: ticketId, question: question)
        let userMessage = SupportChatMessage(role: .user, text: request.trimmedQuestion)

        isLoading = true
        errorMessage = nil
        messages.append(userMessage)

        do {
            let result = try await service.answer(
                request: request,
                conversation: messages,
                apiKey: keychain.readKey()
            )
            messages.append(
                SupportChatMessage(
                    role: .assistant,
                    text: result.answer,
                    debugInfo: result.debugInfo
                )
            )
            question = ""
        } catch {
            messages.removeAll { $0.id == userMessage.id }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "Something went wrong. Please try again."
        }

        isLoading = false
    }
}

