import SwiftUI

struct ChatPromptHistoryView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    @State private var agent: ChatAgent?
    @State private var userMessages: [Message] = []
    @State private var errorMessage: String?
    @State private var sheetState: PromptHistorySheetState?

    var body: some View {
        List {
            if userMessages.isEmpty {
                Text("No user prompts yet.")
                    .foregroundStyle(.secondary)
            }

            ForEach(userMessages.reversed()) { message in
                VStack(alignment: .leading, spacing: 8) {
                    Text(message.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(message.content)
                        .lineLimit(3)

                    Button("Inspect Full vs Compressed") {
                        inspect(message)
                    }
                    .buttonStyle(.bordered)
                    .disabled(agent == nil)
                }
                .padding(.vertical, 6)
            }
        }
        .navigationTitle("Prompt History")
        .onAppear(perform: load)
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { newValue in
                if !newValue { errorMessage = nil }
            }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(errorMessage ?? "")
        }
        .sheet(item: $sheetState) { state in
            PromptComparisonScreen(
                fullSnapshot: state.payload.full,
                compressedSnapshot: state.payload.compressed,
                chatId: chatId,
                requestId: state.payload.requestID
            )
            .ignoresSafeArea()
        }
    }

    private func load() {
        do {
            let chat = try store.loadChat(id: chatId)
            agent = ChatAgent(
                chat: chat,
                store: store,
                client: client,
                apiKeyProvider: { keychain.readKey() }
            )
            userMessages = chat.messages.filter { $0.role == .user }
        } catch {
            errorMessage = "Failed to load prompts."
        }
    }

    private func inspect(_ message: Message) {
        guard let agent else { return }
        do {
            let payload = try agent.makePromptSnapshots(prompt: message.content)
            sheetState = PromptHistorySheetState(payload: payload)
        } catch let error as OpenAIClientError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "Failed to inspect prompt."
        }
    }
}

private struct PromptHistorySheetState: Identifiable {
    let id = UUID()
    let payload: (full: PromptSnapshot, compressed: PromptSnapshot, requestID: UUID)
}
