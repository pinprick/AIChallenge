import SwiftUI

struct ChatsListView: View {
    let store: any ChatStoreProtocol
    let client: OpenAIClient
    let keychain: KeychainManaging

    @State private var chats: [ChatSummary] = []
    @State private var errorMessage: String?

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
                NavigationLink {
                    BenchmarkView()
                } label: {
                    Text("Benchmark")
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
            _ = try store.createChat(systemInstructions: "")
            loadChats()
        } catch {
            errorMessage = "Failed to create chat."
        }
    }

    private func deleteChats(at offsets: IndexSet) {
        do {
            for index in offsets {
                let id = chats[index].id
                try store.deleteChat(id: id)
            }
            loadChats()
        } catch {
            errorMessage = "Failed to delete chat."
        }
    }
}
