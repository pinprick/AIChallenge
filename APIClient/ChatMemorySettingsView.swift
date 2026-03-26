import SwiftUI

private enum OptionalWorkingMode: String, CaseIterable, Identifiable {
    case projectDefault
    case off
    case summaryOnly
    case full

    var id: String { rawValue }
}

private enum OptionalLongTermMode: String, CaseIterable, Identifiable {
    case projectDefault
    case off
    case profileOnly
    case full

    var id: String { rawValue }
}

struct ChatMemorySettingsView: View {
    let chatId: UUID
    let chatStore: any ChatStoreProtocol
    let projectStore: any ProjectStoreProtocol

    @State private var chat: Chat?
    @State private var wmMode: OptionalWorkingMode = .projectDefault
    @State private var ltMode: OptionalLongTermMode = .projectDefault
    @State private var isRAGEnabled: Bool = false
    @State private var rewriteMode: ChatRAGRewriteMode = .off
    @State private var useRelevanceFilter: Bool = false
    @State private var generationBackend: RAGGenerationBackend = .cloud
    @State private var errorMessage: String?

    var body: some View {
        Form {
            if let chat {
                Section("Working Memory") {
                    Picker("Mode", selection: $wmMode) {
                        Text("Use project default").tag(OptionalWorkingMode.projectDefault)
                        Text("Off").tag(OptionalWorkingMode.off)
                        Text("Summary only").tag(OptionalWorkingMode.summaryOnly)
                        Text("Full").tag(OptionalWorkingMode.full)
                    }
                    Text("Resolved: \(resolvedWM(for: chat).title)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Long-term Memory") {
                    Picker("Mode", selection: $ltMode) {
                        Text("Use project default").tag(OptionalLongTermMode.projectDefault)
                        Text("Off").tag(OptionalLongTermMode.off)
                        Text("Profile only").tag(OptionalLongTermMode.profileOnly)
                        Text("Full").tag(OptionalLongTermMode.full)
                    }
                    Text("Resolved: \(resolvedLT(for: chat).title)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Knowledge Base") {
                    Toggle("Use RAG", isOn: $isRAGEnabled)
                    Text(isRAGEnabled ? "Knowledge base retrieval will be added before LLM requests for this chat." : "Chat requests will be sent without knowledge base retrieval.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if isRAGEnabled {
                        Picker("Generation Backend", selection: $generationBackend) {
                            ForEach(RAGGenerationBackend.allCases) { backend in
                                Text(backend.title).tag(backend)
                            }
                        }
                        .pickerStyle(.menu)

                        Picker("Query Rewrite", selection: $rewriteMode) {
                            ForEach(ChatRAGRewriteMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)

                        Toggle("Use Relevance Filter", isOn: $useRelevanceFilter)

                        Text(generationBackend == .local
                             ? "This chat will use local retrieval and local generation. Cloud failures will not affect this flow."
                             : "This chat will use local retrieval and cloud generation.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Text("Advanced retrieval tuning stays in RAG Debug Tools. Chat keeps only the simple switches needed for day-to-day use.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Chat Memory")
        .onAppear(perform: load)
        .onChange(of: wmMode) { _, _ in saveModes() }
        .onChange(of: ltMode) { _, _ in saveModes() }
        .onChange(of: isRAGEnabled) { oldValue, newValue in
            if !oldValue, newValue {
                generationBackend = recommendedGenerationBackend()
            }
            saveModes()
        }
        .onChange(of: generationBackend) { _, _ in saveModes() }
        .onChange(of: rewriteMode) { _, _ in saveModes() }
        .onChange(of: useRelevanceFilter) { _, _ in saveModes() }
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func load() {
        do {
            let loaded = try chatStore.loadChat(id: chatId)
            chat = loaded
            wmMode = loaded.workingMemoryModeOverride.map {
                switch $0 {
                case .off: return .off
                case .summaryOnly: return .summaryOnly
                case .full: return .full
                }
            } ?? .projectDefault

            ltMode = loaded.longTermMemoryModeOverride.map {
                switch $0 {
                case .off: return .off
                case .profileOnly: return .profileOnly
                case .full: return .full
                }
            } ?? .projectDefault
            isRAGEnabled = loaded.isRAGEnabled
            generationBackend = loaded.isRAGEnabled
                ? loaded.ragSettings.generationBackend
                : recommendedGenerationBackend()
            rewriteMode = loaded.ragSettings.rewriteMode
            useRelevanceFilter = loaded.ragSettings.useRelevanceFilter
        } catch {
            errorMessage = "Failed to load chat memory settings."
        }
    }

    private func saveModes() {
        guard var chat else { return }
        chat.workingMemoryModeOverride = {
            switch wmMode {
            case .projectDefault: return nil
            case .off: return .off
            case .summaryOnly: return .summaryOnly
            case .full: return .full
            }
        }()

        chat.longTermMemoryModeOverride = {
            switch ltMode {
            case .projectDefault: return nil
            case .off: return .off
            case .profileOnly: return .profileOnly
            case .full: return .full
            }
        }()
        chat.isRAGEnabled = isRAGEnabled
        chat.ragSettings = ChatRAGSettings(
            rewriteMode: rewriteMode,
            useRelevanceFilter: useRelevanceFilter,
            generationBackend: generationBackend
        )

        chat.updatedAt = Date()
        do {
            try chatStore.save(chat: chat)
            self.chat = chat
            NotificationCenter.default.post(name: .chatUpdated, object: chat.id)
        } catch {
            errorMessage = "Failed to save chat memory settings."
        }
    }

    private func resolvedWM(for chat: Chat) -> WorkingMemoryMode {
        if let override = chat.workingMemoryModeOverride {
            return override
        }
        if let projectId = chat.projectId,
           let project = try? projectStore.loadProject(id: projectId) {
            return project.defaultWorkingMemoryMode
        }
        return .off
    }

    private func resolvedLT(for chat: Chat) -> LongTermMemoryMode {
        if let override = chat.longTermMemoryModeOverride {
            return override
        }
        if let projectId = chat.projectId,
           let project = try? projectStore.loadProject(id: projectId) {
            return project.defaultLongTermMemoryMode
        }
        return .off
    }

    private func recommendedGenerationBackend() -> RAGGenerationBackend {
        AppSettings.llmProviderKind() == .localHTTP ? .local : .cloud
    }
}
