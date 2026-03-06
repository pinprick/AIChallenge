import SwiftUI

struct ChatDetailView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let projectStore: any ProjectStoreProtocol
    let userMemoryStore: any UserMemoryStoreProtocol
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
    @State private var wmSaveText: String?
    @State private var ltSaveText: String?
    @State private var isShowingSavedAlert: Bool = false
    @State private var savedMessage: String = ""
    @State private var promptInspectorPayload: (assembled: AssembledPrompt, wm: WorkingMemoryMode, lt: LongTermMemoryMode)?

    var body: some View {
        VStack(spacing: 12) {
            if let task = agent?.taskContext {
                taskPanel(task)
            }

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
                    ChatMemorySettingsView(
                        chatId: chatId,
                        chatStore: store,
                        projectStore: projectStore
                    )
                } label: {
                    Text("Memory")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                if let payload = promptInspectorPayload {
                    NavigationLink {
                        PromptAssemblyInspectorView(
                            assembled: payload.assembled,
                            wmMode: payload.wm,
                            ltMode: payload.lt
                        )
                    } label: {
                        Text("Inspector")
                    }
                } else {
                    Button("Inspector") {
                        buildPromptInspector()
                    }
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ChatInvariantsOverrideView(chatId: chatId, store: store, projectStore: projectStore)
                } label: {
                    Text("Invariants")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    TaskArtifactsView(chatId: chatId, store: store)
                } label: {
                    Text("Artifacts")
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
        .onChange(of: inputText) { _ in
            buildPromptInspector()
        }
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
        .alert("Saved", isPresented: $isShowingSavedAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(savedMessage)
        }
        .confirmationDialog(
            "Save to Working Memory",
            isPresented: Binding(
                get: { wmSaveText != nil },
                set: { if !$0 { wmSaveText = nil } }
            )
        ) {
            ForEach(WorkingMemorySaveType.allCases) { type in
                Button(type.rawValue.capitalized) {
                    saveToWorkingMemory(type)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Save to Long-term Memory",
            isPresented: Binding(
                get: { ltSaveText != nil },
                set: { if !$0 { ltSaveText = nil } }
            )
        ) {
            ForEach(LongTermSaveType.allCases) { type in
                Button(type.rawValue.capitalized) {
                    saveToLongTerm(type)
                }
            }
            Button("Cancel", role: .cancel) {}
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
                .contextMenu {
                    Button("Save to Working Memory") {
                        wmSaveText = message.content
                    }
                    Button("Save to Long-term Memory") {
                        ltSaveText = message.content
                    }
                }
        }
    }

    @ViewBuilder
    private func taskPanel(_ task: TaskContext) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Task: \(task.stage.rawValue.capitalized)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("Step \(stageProgressText(for: task.stage))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if task.isPaused {
                    Text("Paused")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.2))
                        .clipShape(Capsule())
                }
            }
            Text(task.expectedAction.isEmpty ? "No expected action." : task.expectedAction)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                if task.isPaused {
                    Button("Resume") { resumeTask() }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Pause") { pauseTask() }
                        .buttonStyle(.bordered)
                }
                if task.stage == .planning && task.isPlanComplete {
                    Button("Approve Plan") { approvePlan() }
                        .buttonStyle(.borderedProminent)
                }
                if task.stage == .validation && task.validationDecision?.lowercased() == "pass" {
                    Button("Finish") { finishTask() }
                        .buttonStyle(.borderedProminent)
                }
            }
            if let violations = agent?.invariantViolations, !violations.isEmpty {
                Text("Invariant conflicts: \(violations.count)")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func stageProgressText(for stage: TaskStage) -> String {
        let allStages: [TaskStage] = [.planning, .execution, .validation, .done]
        let current = (allStages.firstIndex(of: stage) ?? 0) + 1
        return "\(current)/\(allStages.count)"
    }

    private func loadChat() {
        do {
            let chat = try store.loadChat(id: chatId)
            agent = ChatAgent(
                chat: chat,
                store: store,
                client: client,
                projectStore: projectStore,
                userMemoryStore: userMemoryStore,
                apiKeyProvider: { keychain.readKey() }
            )
            messages = chat.messages
            chatTitle = chat.title
            latestTurn = chat.turns.last
            buildPromptInspector()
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
            buildPromptInspector()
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

    private func buildPromptInspector() {
        guard let agent else {
            promptInspectorPayload = nil
            return
        }
        let pending = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let pendingMessage = pending.isEmpty ? nil : Message(chatId: chatId, role: .user, content: pending)
        let assembler = PromptAssembler(projectStore: projectStore, userMemoryStore: userMemoryStore)
        let stagePrompt = agent.taskContext.map { StagePromptFactory.prompt(for: $0.stage) }
        let baseInstructions = [AppSettings.instructionPreset().instructionsString, stagePrompt]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        let assembled = assembler.assemble(
            chat: agent.chat,
            sessionMessages: agent.messages,
            currentUserMessage: pendingMessage,
            baseInstructions: baseInstructions.isEmpty ? nil : baseInstructions,
            taskContext: agent.taskContext,
            planArtifact: agent.planArtifact,
            executionArtifact: agent.executionArtifact,
            validationArtifact: agent.validationArtifact,
            invariants: resolvedInvariants(for: agent.chat),
            invariantEnforcementMode: AppSettings.invariantEnforcementMode()
        )
        let modes = resolvedModes(for: agent.chat)
        promptInspectorPayload = (assembled, modes.wm, modes.lt)
    }

    private func pauseTask() {
        do {
            try agent?.pauseTask()
            refreshChatState()
        } catch {
            errorMessage = "Failed to pause task."
        }
    }

    private func resumeTask() {
        do {
            try agent?.resumeTask()
            refreshChatState()
        } catch {
            errorMessage = "Failed to resume task."
        }
    }

    private func approvePlan() {
        do {
            try agent?.approvePlan()
            refreshChatState()
        } catch {
            errorMessage = "Failed to approve plan."
        }
    }

    private func finishTask() {
        do {
            try agent?.finishTask()
            refreshChatState()
        } catch {
            errorMessage = "Failed to finish task."
        }
    }

    private func refreshChatState() {
        guard let current = agent else { return }
        messages = current.messages
        chatTitle = current.title
        latestTurn = current.turns.last
        buildPromptInspector()
        onChatChanged()
    }

    private func resolvedInvariants(for chat: Chat) -> [AnyInvariant] {
        if let override = chat.invariantsOverride {
            return override
        }
        guard let projectId = chat.projectId,
              let project = try? projectStore.loadProject(id: projectId) else {
            return []
        }
        return project.invariants
    }

    private func resolvedModes(for chat: Chat) -> (wm: WorkingMemoryMode, lt: LongTermMemoryMode) {
        if let projectId = chat.projectId,
           let project = try? projectStore.loadProject(id: projectId) {
            return (
                chat.workingMemoryModeOverride ?? project.defaultWorkingMemoryMode,
                chat.longTermMemoryModeOverride ?? project.defaultLongTermMemoryMode
            )
        }
        return (
            chat.workingMemoryModeOverride ?? .off,
            chat.longTermMemoryModeOverride ?? .off
        )
    }

    private func saveToWorkingMemory(_ type: WorkingMemorySaveType) {
        guard let text = wmSaveText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            wmSaveText = nil
            return
        }
        guard let agent else { return }
        guard let projectId = agent.chat.projectId else {
            errorMessage = "Chat is not linked to a project."
            wmSaveText = nil
            return
        }
        do {
            var project = try projectStore.loadProject(id: projectId)
            switch type {
            case .goal:
                project.workingMemory.structured.goal = text
            case .constraint:
                project.workingMemory.structured.constraints.append(text)
            case .decision:
                project.workingMemory.structured.decisions.append(text)
            case .todo:
                project.workingMemory.structured.todo.append(text)
            case .glossary:
                project.workingMemory.structured.glossary.append(text)
            case .artifact:
                project.workingMemory.structured.artifacts.append(text)
            }
            project.updatedAt = Date()
            project.workingMemory.updatedAt = Date()
            try projectStore.saveProject(project)
            savedMessage = "Saved to Working Memory."
            isShowingSavedAlert = true
            wmSaveText = nil
            buildPromptInspector()
        } catch {
            errorMessage = "Failed to save to Working Memory."
            wmSaveText = nil
        }
    }

    private func saveToLongTerm(_ type: LongTermSaveType) {
        guard let text = ltSaveText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            ltSaveText = nil
            return
        }
        do {
            var memory = try userMemoryStore.load()
            switch type {
            case .preference:
                memory.updateActiveProfile { profile in
                    profile.style = text
                }
            case .fact:
                memory.facts.append(text)
            case .policy:
                memory.policies.append(text)
            }
            memory.updatedAt = Date()
            try userMemoryStore.save(memory)
            savedMessage = "Saved to Long-term Memory."
            isShowingSavedAlert = true
            ltSaveText = nil
            buildPromptInspector()
        } catch {
            errorMessage = "Failed to save to Long-term Memory."
            ltSaveText = nil
        }
    }
}
