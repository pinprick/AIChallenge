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
    private let openAIClient: OpenAIClient
    private let keychainManager: KeychainManager

    init() {
        self.chatStore = FileChatStore()
        self.openAIClient = OpenAIClient()
        self.keychainManager = KeychainManager()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                store: chatStore,
                client: openAIClient,
                keychain: keychainManager
            )
        }
    }
}
