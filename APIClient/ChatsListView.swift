import SwiftUI

extension Notification.Name {
    static let chatDeleted = Notification.Name("chatDeleted")
    static let chatUpdated = Notification.Name("chatUpdated")
}

struct ChatsListView: View {
    let store: any ChatStoreProtocol
    let projectStore: any ProjectStoreProtocol
    let userMemoryStore: any UserMemoryStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    @State private var chats: [ChatSummary] = []
    @State private var errorMessage: String?
    @State private var chatPendingDeletion: ChatSummary?

    var body: some View {
        List {
            if chats.isEmpty {
                Text("No chats yet. Tap + to create one.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(chats) { chat in
                    NavigationLink {
                        ChatDetailView(
                            chatId: chat.id,
                            store: store,
                            projectStore: projectStore,
                            userMemoryStore: userMemoryStore,
                            client: client,
                            keychain: keychain,
                            onChatChanged: loadChats
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(chat.title)
                                .font(.body)
                                .lineLimit(1)
                            Text(chat.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete(perform: deleteChats)
            }
        }
        .navigationTitle("Chats")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack {
                    NavigationLink {
                        BenchmarkView()
                    } label: {
                        Text("Benchmark")
                    }

                    NavigationLink {
                        TokenDebugView(
                            store: store,
                            client: client,
                            keychain: keychain
                        )
                    } label: {
                        Text("Token Debug")
                    }
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink {
                    SettingsView()
                } label: {
                    Text("Settings")
                }

                Button {
                    createChat()
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .onAppear(perform: loadChats)
        .onReceive(NotificationCenter.default.publisher(for: .chatUpdated)) { _ in
            loadChats()
        }
        .confirmationDialog(
            "Delete chat?",
            isPresented: Binding(
                get: { chatPendingDeletion != nil },
                set: { newValue in
                    if !newValue {
                        chatPendingDeletion = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let chatPendingDeletion {
                    deleteConfirmed(chatPendingDeletion)
                }
            }
            Button("Cancel", role: .cancel) {
                chatPendingDeletion = nil
            }
        } message: {
            Text("This will remove the chat and its history. This can't be undone.")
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

    private func loadChats() {
        do {
            chats = try store.loadChats()
        } catch {
            errorMessage = "Failed to load chats."
        }
    }

    private func createChat() {
        do {
            _ = try store.createChat(systemInstructions: "", projectId: nil)
            // default chat is not bound to any project
            loadChats()
        } catch {
            errorMessage = "Failed to create chat."
        }
    }

    private func deleteChats(at offsets: IndexSet) {
        guard let firstIndex = offsets.first else { return }
        chatPendingDeletion = chats[firstIndex]
    }

    private func deleteConfirmed(_ chat: ChatSummary) {
        chatPendingDeletion = nil

        Task {
            do {
                try await store.deleteChat(id: chat.id)

                await MainActor.run {
                    print("Deleted chat \(chat.id.uuidString) (\(chat.title))")
                    chats.removeAll { $0.id == chat.id }
                    NotificationCenter.default.post(name: .chatDeleted, object: chat.id)
                }
            } catch {
                await MainActor.run {
                    errorMessage = "Failed to delete chat."
                }
            }
        }
    }
}
