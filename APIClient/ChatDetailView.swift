import SwiftUI

struct ChatDetailView: View {
    private enum ResponseContentMode: String, CaseIterable, Identifiable {
        case artifact = "Artifact"
        case json = "JSON"
        var id: String { rawValue }
    }

    private enum ProfilePickerValue: String, CaseIterable, Identifiable {
        case auto
        case development
        case research
        case schedule
        case simple
        var id: String { rawValue }
    }

    let chatId: UUID
    let store: any ChatStoreProtocol
    let projectStore: any ProjectStoreProtocol
    let userMemoryStore: any UserMemoryStoreProtocol
    let client: any LLMClient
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
    @State private var promptInspectorPayload: (assembled: AssembledPrompt, wm: WorkingMemoryMode, lt: LongTermMemoryMode, rag: ChatRAGDebugSnapshot?)?
    @State private var responseMode: ResponseContentMode = .artifact
    @State private var expandedArtifactIDs: Set<String> = []
    @State private var isRawJSONExpanded: Bool = false
    @State private var isGroundedQuotesExpanded: Bool = false
    @State private var loadingStatusText: String = "Thinking..."
    @State private var shareURL: URL?
    @State private var isShowingShareSheet: Bool = false

    var body: some View {
        VStack(spacing: 12) {
            if let task = agent?.taskContext {
                taskPanel(task)
            }

            if let agent, agent.isRAGEnabled {
                ragEnabledBadge
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(messages) { message in
                        messageBubble(message)
                    }
                    if let agent {
                        responseSection(
                            artifacts: agent.taskArtifacts,
                            rawJSON: agent.lastRawJSONResponse,
                            reviewResult: agent.lastCodeReviewResult,
                            fileAssistantResult: agent.lastFileAssistantResult,
                            scheduleResponse: agent.lastScheduleResponse,
                            latestTrace: agent.agentRunTraces.last,
                            conversationMode: agent.taskContext?.conversationMode ?? .simpleChat
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if isLoading {
                ProgressView(loadingStatusText)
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
                            ltMode: payload.lt,
                            ragDebugSnapshot: payload.rag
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
                if let agent {
                    NavigationLink {
                        ExecutionTraceListView(traces: agent.agentRunTraces)
                    } label: {
                        Text("Trace")
                    }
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
        .onReceive(NotificationCenter.default.publisher(for: .chatUpdated)) { notification in
            guard let updatedChatID = notification.object as? UUID, updatedChatID == chatId else { return }
            loadChat()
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
        .sheet(isPresented: $isShowingShareSheet, onDismiss: { shareURL = nil }) {
            if let shareURL {
                ShareSheet(activityItems: [shareURL])
            }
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

            if message.role == .assistant, let grounding = message.grounding {
                groundedMessageCard(grounding)
            }
        }
    }

    @ViewBuilder
    private func taskPanel(_ task: TaskContext) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if task.conversationMode == .structuredTask {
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
            } else {
                Text("Simple Chat")
                    .font(.subheadline.weight(.semibold))
                Text("Plain text conversation mode. Task workflow is disabled for this profile.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Text("Profile: \(task.effectiveProfile.title) (\(task.profileSelectionMode == .manual ? "Manual" : "Auto"))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("Profile", selection: profilePickerBinding(for: task)) {
                    Text("Auto").tag(ProfilePickerValue.auto)
                    Text("Development").tag(ProfilePickerValue.development)
                    Text("Research").tag(ProfilePickerValue.research)
                    Text("Schedule").tag(ProfilePickerValue.schedule)
                    Text("Simple").tag(ProfilePickerValue.simple)
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }

            if task.conversationMode == .structuredTask {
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

    @ViewBuilder
    private func groundedMessageCard(_ grounding: MessageGrounding) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Grounded RAG")
                .font(.subheadline.weight(.semibold))

            Text(grounding.answer)
                .font(.footnote)
                .textSelection(.enabled)

            if grounding.isInsufficientContext {
                Text("Недостаточно данных. Уточните вопрос.")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            if !grounding.sources.isEmpty {
                Text("Sources")
                    .font(.caption.weight(.semibold))
                ForEach(grounding.sources) { source in
                    Text("\(source.source) • \((source.section.isEmpty ? "—" : source.section)) • \(source.chunkID)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !grounding.quotes.isEmpty {
                DisclosureGroup("Quotes (\(grounding.quotes.count))", isExpanded: $isGroundedQuotesExpanded) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(grounding.quotes) { quote in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(quote.chunkID)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                Text("\"\(quote.text)\"")
                                    .font(.caption)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func responseSection(
        artifacts: [TaskArtifact],
        rawJSON: String?,
        reviewResult: CodeReviewResult?,
        fileAssistantResult: FileAssistantResult?,
        scheduleResponse: ScheduleLLMResponse?,
        latestTrace: AgentRunTrace?,
        conversationMode: ConversationMode
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reviewResult {
                reviewResultCard(reviewResult)
            }

            if let fileAssistantResult {
                fileAssistantCard(fileAssistantResult)
            }

            if conversationMode == .structuredTask, let scheduleResponse {
                scheduleDebugCard(scheduleResponse)
            }

            if let latestTrace {
                latestTraceCard(latestTrace)
            }

            if conversationMode == .structuredTask {
                Picker("Response", selection: $responseMode) {
                    ForEach(ResponseContentMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                switch responseMode {
                case .artifact:
                    if artifacts.isEmpty {
                        Text("No artifacts yet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(artifacts) { artifact in
                            artifactCard(artifact)
                        }
                    }
                case .json:
                    VStack(alignment: .leading, spacing: 8) {
                        Button(isRawJSONExpanded ? "Hide Raw JSON" : "Show Raw JSON") {
                            isRawJSONExpanded.toggle()
                        }
                        .buttonStyle(.bordered)

                        if isRawJSONExpanded {
                            Text(rawJSON ?? "No raw JSON available.")
                                .font(.system(.footnote, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(8)
                                .background(Color(.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            } else {
                Text("Structured artifacts and raw JSON are disabled for Simple profile.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder
    private func reviewResultCard(_ result: CodeReviewResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Latest Review")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Share") {
                    shareReview(result)
                }
                .buttonStyle(.bordered)
            }

            if let branch = result.branch, !branch.isEmpty {
                Text("Branch: \(branch)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            Text(result.summary)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)

            Text("Bugs: \(result.bugs.count) • Architecture: \(result.architectureIssues.count) • Recommendations: \(result.recommendations.count)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func fileAssistantCard(_ result: FileAssistantResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Latest File Assistant")
                .font(.subheadline.weight(.semibold))

            Text(result.summary)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)

            Text("Task: \(result.request.taskType.rawValue) • Tools: \(result.toolCalls.count) • Files: \(result.analyzedFiles.count)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

            if !result.analyzedFiles.isEmpty {
                Text(result.analyzedFiles.prefix(4).map { "• \($0)" }.joined(separator: "\n"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let editResult = result.editResult {
                Text("Updated: \(editResult.path)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                if let diff = editResult.diff, !diff.isEmpty {
                    Text(diff)
                        .font(.system(.caption2, design: .monospaced))
                        .lineLimit(10)
                        .textSelection(.enabled)
                        .padding(8)
                        .background(Color(.quaternarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func latestTraceCard(_ trace: AgentRunTrace) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Latest Execution Trace")
                .font(.subheadline.weight(.semibold))
            Text("\(trace.steps.count) steps • \(trace.totalDurationMs) ms • \(trace.status.rawValue)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

            ForEach(trace.steps.prefix(4)) { step in
                Text("Step \(step.stepIndex): \((step.toolName ?? step.resultSummary ?? step.actionType.rawValue).condensedSummary(limit: 90))")
                    .font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func scheduleDebugCard(_ response: ScheduleLLMResponse) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Schedule Debug")
                .font(.subheadline.weight(.semibold))
            Text("Intent: \(response.intent.rawValue)")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Text(response.assistantMessage)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)

            if let schedule = response.schedule {
                Text("Kind: \(schedule.kind.rawValue)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text("Title: \(schedule.title)")
                    .font(.footnote)
                Text("Prompt: \(schedule.prompt)")
                    .font(.footnote)
                Text("intervalMinutes: \(schedule.intervalMinutes.map(String.init) ?? "nil") | runAt: \(schedule.runAt ?? "nil")")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                if !schedule.parameters.isEmpty {
                    Text("Parameters")
                        .font(.caption.weight(.semibold))
                    Text(prettyParameters(schedule.parameters))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .padding(8)
                        .background(Color(.tertiarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func artifactCard(_ artifact: TaskArtifact) -> some View {
        let isExpanded = expandedArtifactIDs.contains(artifact.id)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(artifact.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(artifact.type.rawValue)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text(artifact.stage.rawValue)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            if let content = artifact.content, !content.isEmpty {
                Text(content)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(isExpanded ? nil : 6)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let items = artifact.items, !items.isEmpty {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    Text("\(index + 1). \(item)")
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if let language = artifact.language, !language.isEmpty {
                Text("Language: \(language)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button(isExpanded ? "Collapse" : "Expand") {
                toggleArtifactExpansion(artifact.id)
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func stageProgressText(for stage: TaskStage) -> String {
        let allStages: [TaskStage] = [.planning, .execution, .validation, .done]
        let current = (allStages.firstIndex(of: stage) ?? 0) + 1
        return "\(current)/\(allStages.count)"
    }

    private func toggleArtifactExpansion(_ id: String) {
        if expandedArtifactIDs.contains(id) {
            expandedArtifactIDs.remove(id)
        } else {
            expandedArtifactIDs.insert(id)
        }
    }

    private func profilePickerBinding(for task: TaskContext) -> Binding<ProfilePickerValue> {
        Binding(
            get: {
                if task.profileSelectionMode == .auto {
                    return .auto
                }
                switch task.effectiveProfile {
                case .development: return .development
                case .research: return .research
                case .schedule: return .schedule
                case .simple: return .simple
                }
            },
            set: { value in
                applyProfilePickerSelection(value)
            }
        )
    }

    private func applyProfilePickerSelection(_ value: ProfilePickerValue) {
        do {
            switch value {
            case .auto:
                try agent?.setProfileAuto()
            case .development:
                try agent?.setManualProfile(.development)
            case .research:
                try agent?.setManualProfile(.research)
            case .schedule:
                try agent?.setManualProfile(.schedule)
            case .simple:
                try agent?.setManualProfile(.simple)
            }
            refreshChatState()
        } catch {
            errorMessage = "Failed to update profile."
        }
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
            try agent?.ensureTaskContextInitialized()
            messages = agent?.messages ?? chat.messages
            chatTitle = agent?.title ?? chat.title
            latestTurn = agent?.turns.last ?? chat.turns.last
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
        if CodeReviewCommand.parse(trimmed) != nil {
            loadingStatusText = "Running review pipeline..."
        } else if FileAssistantCommand.parse(trimmed) != nil {
            loadingStatusText = "Running file assistant..."
        } else {
            loadingStatusText = "Thinking..."
        }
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
        loadingStatusText = "Thinking..."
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
        let conversationMode = agent.taskContext?.conversationMode ?? .simpleChat
        let stagePrompt: String? = agent.taskContext.flatMap { task in
            guard task.conversationMode == .structuredTask, task.effectiveProfile != .schedule else {
                return nil
            }
            return StagePromptFactory.prompt(
                for: task.stage,
                effectiveProfile: task.effectiveProfile,
                profileSource: task.profileSelectionMode
            )
        }
        let profileInstruction: String? = agent.taskContext.flatMap { task in
            guard task.conversationMode == .structuredTask else {
                return nil
            }
            return TaskProfileInstructionProvider.instruction(for: task.effectiveProfile)
        }
        let baseInstructions = [AppSettings.instructionPreset().instructionsString, profileInstruction, stagePrompt]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        let assembled = assembler.assemble(
            chat: agent.chat,
            sessionMessages: agent.messages,
            currentUserMessage: pendingMessage,
            baseInstructions: baseInstructions.isEmpty ? nil : baseInstructions,
            knowledgeBaseContext: pendingMessage == nil ? agent.lastRAGContext : nil,
            taskContext: agent.taskContext,
            includeTaskState: conversationMode == .structuredTask,
            planArtifact: agent.planArtifact,
            executionArtifact: agent.executionArtifact,
            validationArtifact: agent.validationArtifact,
            invariants: resolvedInvariants(for: agent.chat),
            invariantEnforcementMode: AppSettings.invariantEnforcementMode()
        )
        let modes = resolvedModes(for: agent.chat)
        promptInspectorPayload = (assembled, modes.wm, modes.lt, agent.lastRAGDebugSnapshot)
    }

    private var ragEnabledBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: "books.vertical.fill")
                .foregroundStyle(.blue)
            Text(ragStatusText)
                .font(.caption.weight(.semibold))
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.blue.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var ragStatusText: String {
        guard let agent else { return "RAG enabled for this chat" }
        let backend = agent.generationBackendTitle
        let model = agent.generationModelName
        let rewrite = "Rewrite \(agent.ragSettings.rewriteMode.title)"
        let filter = agent.ragSettings.useRelevanceFilter ? "Filter on" : "Filter off"
        return "RAG enabled • \(backend) • \(model) • \(rewrite) • \(filter)"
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

    private func prettyParameters(_ parameters: [String: RawJSONValue]) -> String {
        let object = RawJSONValue.object(parameters)
        return object.prettyPrintedString() ?? "{}"
    }

    private func shareReview(_ result: CodeReviewResult) {
        do {
            shareURL = try CodeReviewExporter.exportMarkdownFile(for: result)
            isShowingShareSheet = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
