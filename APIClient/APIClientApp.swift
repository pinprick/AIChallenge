//
//  APIClientApp.swift
//  APIClient
//
//  Created by Igor Shvetsov on 16.02.2026.
//

import SwiftUI

@main
struct APIClientApp: App {
    private let chatStore: FileChatStore
    private let projectStore: LocalProjectStore
    private let userMemoryStore: LocalUserMemoryStore
    private let openAIClient: OpenAIClient
    private let keychainManager: KeychainManager

    init() {
        self.chatStore = FileChatStore()
        self.projectStore = LocalProjectStore.shared
        self.userMemoryStore = LocalUserMemoryStore.shared
        self.openAIClient = OpenAIClient()
        self.keychainManager = KeychainManager()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                store: chatStore,
                projectStore: projectStore,
                userMemoryStore: userMemoryStore,
                client: openAIClient,
                keychain: keychainManager
            )
        }
    }
}
