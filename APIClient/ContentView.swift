//
//  ContentView.swift
//  APIClient
//
//  Created by Igor Shvetsov on 16.02.2026.
//

import SwiftUI

struct ContentView: View {
    let store: any ChatStoreProtocol
    let projectStore: any ProjectStoreProtocol
    let userMemoryStore: any UserMemoryStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    var body: some View {
        TabView {
            NavigationStack {
                ProjectsView(
                    chatStore: store,
                    projectStore: projectStore,
                    client: client,
                    keychain: keychain,
                    userMemoryStore: userMemoryStore
                )
            }
            .tabItem {
                Label("Projects", systemImage: "folder")
            }

            NavigationStack {
                ChatsListView(
                    store: store,
                    projectStore: projectStore,
                    userMemoryStore: userMemoryStore,
                    client: client,
                    keychain: keychain
                )
            }
            .tabItem {
                Label("Chats", systemImage: "bubble.left.and.bubble.right")
            }

            NavigationStack {
                SupportChatView()
            }
            .tabItem {
                Label("Support", systemImage: "person.text.rectangle")
            }

            NavigationStack {
                LongTermMemoryView(store: userMemoryStore)
            }
            .tabItem {
                Label("Memory", systemImage: "brain")
            }

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView(
            store: FileChatStore(),
            projectStore: LocalProjectStore.shared,
            userMemoryStore: LocalUserMemoryStore.shared,
            client: AppLLMClient(),
            keychain: KeychainManager()
        )
    }
}
