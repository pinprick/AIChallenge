//
//  APIClientApp.swift
//  APIClient
//
//  Created by Igor Shvetsov on 16.02.2026.
//

import SwiftUI

@main
struct APIClientApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let chatStore: FileChatStore
    private let projectStore: LocalProjectStore
    private let userMemoryStore: LocalUserMemoryStore
    private let openAIClient: OpenAIClient
    private let keychainManager: KeychainManager
    private let scheduledTaskPollingService: ScheduledTaskPollingService
    private let scheduledTaskRegistry: ScheduledTaskRegistry
    private let scheduledTaskPollingCoordinator: ScheduledTaskPollingCoordinator

    init() {
        self.chatStore = FileChatStore()
        self.projectStore = LocalProjectStore.shared
        self.userMemoryStore = LocalUserMemoryStore.shared
        self.openAIClient = OpenAIClient()
        self.keychainManager = KeychainManager()
        self.scheduledTaskPollingService = ScheduledTaskPollingService(store: chatStore)
        self.scheduledTaskRegistry = ScheduledTaskRegistry(store: chatStore)
        self.scheduledTaskPollingCoordinator = ScheduledTaskPollingCoordinator(
            pollingService: scheduledTaskPollingService,
            registry: scheduledTaskRegistry
        )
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
        .onChange(of: scenePhase) { newPhase in
            switch newPhase {
            case .active:
                scheduledTaskPollingCoordinator.appDidBecomeActive()
            case .inactive, .background:
                scheduledTaskPollingCoordinator.appDidBecomeInactive()
            @unknown default:
                scheduledTaskPollingCoordinator.appDidBecomeInactive()
            }
        }
    }
}
