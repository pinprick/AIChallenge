import SwiftUI

struct ChatDetailView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let client: OpenAIClient
    let keychain: KeychainManaging
    let onChatChanged: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var agent: ChatAgent?
    @State private var messages: [Message] = []
    @State private var chatTitle: String = "Chat"
    @State private var inputText: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var latestTurn: TurnRecord?

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(messages) { message in
                        messageBubble(message)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if isLoading {
                ProgressView("Thinking...")
            }

            if let latestTurn {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Last metrics")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(metricsPreview(for: latestTurn))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Prompt")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextEditor(text: $inputText)
                    .frame(minHeight: 80, maxHeight: 120)
                    .padding(8)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Button {
                Task {
                    await sendMessage()
                }
            } label: {
                HStack {
                    Spacer()
                    Text("Send")
                        .fontWeight(.semibold)
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isLoading || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || agent == nil)
        }
        .padding()
        .navigationTitle(chatTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ChatPromptHistoryView(
                        chatId: chatId,
                        store: store,
                        client: client,
                        keychain: keychain
                    )
                } label: {
                    Text("Prompts")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ContextComparisonView(
                        chatId: chatId,
                        store: store,
                        client: client,
                        keychain: keychain
                    )
                } label: {
                    Text("Compare")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    FactsMemoryView(
                        chatId: chatId,
                        store: store,
                        client: client,
                        keychain: keychain
                    )
                } label: {
                    Text("Facts")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    BranchingControlView(
                        chatId: chatId,
                        store: store,
                        client: client,
                        keychain: keychain
                    )
                } label: {
                    Text("Branches")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    StrategyBenchmarkView(
                        chatId: chatId,
                        store: store,
                        client: client,
                        keychain: keychain
                    )
                } label: {
                    Text("Strategies")
                }
            }
        }
        .onAppear(perform: loadChat)
        .onReceive(NotificationCenter.default.publisher(for: .chatDeleted)) { notification in
            guard let deletedChatID = notification.object as? UUID else { return }
            if deletedChatID == chatId {
                dismiss()
            }
        }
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
    }

    @ViewBuilder
    private func messageBubble(_ message: Message) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(message.role.rawValue.capitalized)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(message.content)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func loadChat() {
        do {
            let chat = try store.loadChat(id: chatId)
            agent = ChatAgent(
                chat: chat,
                store: store,
                client: client,
                apiKeyProvider: { keychain.readKey() }
            )
            messages = chat.messages
            chatTitle = chat.title
            latestTurn = chat.turns.last
        } catch {
            errorMessage = "Failed to load chat."
        }
    }

    private func sendMessage() async {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let agent else { return }

        isLoading = true
        errorMessage = nil

        do {
            let response = try await agent.send(userText: trimmed)
            messages = agent.messages
            chatTitle = agent.title
            latestTurn = response.turn
            inputText = ""
            onChatChanged()
        } catch let error as OpenAIClientError {
            errorMessage = error.userMessage
            latestTurn = agent.turns.last
        } catch {
            errorMessage = "Something went wrong. Please try again."
            latestTurn = agent.turns.last
        }

        isLoading = false
    }

    private func metricsPreview(for turn: TurnRecord) -> String {
        let metrics = turn.metrics
        let costText: String
        if let cost = metrics.costTotal {
            costText = String(format: "$%.6f", cost)
        } else {
            costText = "—"
        }

        return "user=\(metrics.userMessageTokens) history=\(metrics.historyTokens) input=\(metrics.requestInputTokens) output=\(metrics.responseOutputTokens) total=\(metrics.totalTokens) cost=\(costText)"
    }
}
