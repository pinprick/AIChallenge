//
//  ContentView.swift
//  APIClient
//
//  Created by Igor Shvetsov on 16.02.2026.
//

import SwiftUI

struct ContentView: View {
    let store: any ChatStoreProtocol
    let client: OpenAIClient
    let keychain: KeychainManaging

    var body: some View {
        NavigationStack {
            ChatsListView(
                store: store,
                client: client,
                keychain: keychain
            )
        }
    }
}

#Preview {
    ContentView(
        store: FileChatStore(),
        client: OpenAIClient(),
        keychain: KeychainManager()
    )
}
