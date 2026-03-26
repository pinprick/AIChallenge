import SwiftUI

struct ContextComparisonView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    @State private var agent: ChatAgent?
    @State private var promptText: String = ""
    @State private var entries: [BenchmarkEntry] = []
    @State private var ragRuns: [RAGComparisonRun] = []
    @State private var isRunning: Bool = false
    @State private var errorMessage: String?
    @State private var promptInspectorSheetState: PromptInspectorSheetState?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                promptSection
                actionSection

                if isRunning {
                    ProgressView("Running comparison...")
                }

                ragHistorySection
                historySection
            }
            .padding()
        }
        .navigationTitle("Context Compare")
        .onAppear(perform: loadChat)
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
        .sheet(item: $promptInspectorSheetState) { state in
            PromptComparisonScreen(
                fullSnapshot: state.payload.full,
                compressedSnapshot: state.payload.compressed,
                chatId: chatId,
                requestId: state.payload.requestID
            )
            .ignoresSafeArea()
        }
    }

    private var promptSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Run comparison on last user prompt")
                .font(.headline)

            TextEditor(text: $promptText)
                .frame(minHeight: 80, maxHeight: 140)
                .padding(8)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        Button {
            Task {
                await runComparison()
            }
        } label: {
            actionLabel("Run Full vs Compressed")
        }
        .buttonStyle(.borderedProminent)
        .disabled(isRunning || agent == nil)

        Button {
            inspectPrompt()
        } label: {
            actionLabel("Inspect Prompt (Full vs Compressed)")
        }
        .buttonStyle(.bordered)
        .disabled(agent == nil)

        if agent?.isRAGEnabled == true {
            Button {
                Task {
                    await runRAGComparison()
                }
            } label: {
                actionLabel("Run Local vs Cloud RAG")
            }
            .buttonStyle(.borderedProminent)
            .disabled(isRunning || agent == nil)
        }
    }

    @ViewBuilder
    private var ragHistorySection: some View {
        if !ragRuns.isEmpty {
            Text("RAG Backend Compare")
                .font(.headline)

            ForEach(ragRuns.sorted(by: { $0.createdAt > $1.createdAt })) { run in
                ragRunRow(run)
                Divider()
            }
        }
    }

    @ViewBuilder
    private var historySection: some View {
        if !entries.isEmpty {
            Text("History")
                .font(.headline)

            ForEach(entries.sorted(by: { $0.createdAt > $1.createdAt })) { entry in
                benchmarkRow(entry)
                Divider()
            }
        }
    }

    private func actionLabel(_ text: String) -> some View {
        HStack {
            Spacer()
            Text(text)
                .fontWeight(.semibold)
            Spacer()
        }
    }

    private func ragRunRow(_ run: RAGComparisonRun) -> some View {
        NavigationLink {
            RAGComparisonDetailView(
                chatId: chatId,
                store: store,
                run: run
            )
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(run.query)
                        .lineLimit(1)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(run.createdAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    metric("retr", "\(run.retrievalLatencyMs) ms")
                    metric("chunks", "\(run.retrievalResultCount)")
                }
                .font(.caption.monospacedDigit())

                ForEach(Array(run.attempts.enumerated()), id: \.element.id) { _, attempt in
                    HStack {
                        Text(attempt.backend.shortTitle)
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Text(attempt.succeeded ? "\(attempt.pipelineLatencyMs) ms" : (attempt.errorSummary ?? "Failed"))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(attempt.succeeded ? Color.secondary : Color.red)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    private func benchmarkRow(_ entry: BenchmarkEntry) -> some View {
        NavigationLink {
            ComparisonEntryDetailView(entry: entry)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(entry.mode == .fullHistory ? "Full" : "Compressed")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text(entry.createdAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(entry.responseText ?? entry.errorDescription ?? "—")
                    .lineLimit(2)
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    metric("in", "\(entry.inputTokens)")
                    metric("out", "\(entry.outputTokens)")
                    metric("total", "\(entry.totalTokens)")
                    metric("ms", "\(entry.latencyMs)")
                    metric("msgs", "\(entry.payloadMessageCount)")
                    metric("sum", "\(entry.summaryBlocksUsed)")
                }
                .font(.caption.monospacedDigit())
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
        }
    }

    private func loadChat() {
        do {
            let chat = try store.loadChat(id: chatId)
            let loadedAgent = ChatAgent(
                chat: chat,
                store: store,
                client: client,
                apiKeyProvider: { keychain.readKey() }
            )
            self.agent = loadedAgent
            self.entries = chat.benchmarkEntries
            self.ragRuns = chat.ragComparisonRuns
            self.promptText = chat.messages.last(where: { $0.role == .user })?.content ?? ""
        } catch {
            errorMessage = "Failed to load chat."
        }
    }

    private func runComparison() async {
        guard let agent else { return }
        isRunning = true

        do {
            let result = try await agent.runComparison(prompt: promptText)
            entries.append(contentsOf: result)
        } catch let error as OpenAIClientError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "Comparison failed."
        }

        isRunning = false
    }

    private func runRAGComparison() async {
        guard let agent else { return }
        isRunning = true

        do {
            let run = try await agent.runRAGComparison(prompt: promptText)
            ragRuns.append(run)
        } catch let error as OpenAIClientError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "RAG backend comparison failed."
        }

        isRunning = false
    }

    private func inspectPrompt() {
        guard let agent else { return }
        do {
            let payload = try agent.makePromptSnapshots(prompt: promptText)
            promptInspectorSheetState = PromptInspectorSheetState(payload: payload)
        } catch let error as OpenAIClientError {
            errorMessage = error.userMessage
        } catch {
            errorMessage = "Failed to build prompt snapshots."
        }
    }
}

struct RAGComparisonDetailView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let run: RAGComparisonRun

    @State private var selectedBackend: RAGGenerationBackend?
    @State private var notes: String = ""
    @State private var saveMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                info("Query", run.query)
                info("Retrieval latency", "\(run.retrievalLatencyMs) ms")
                info("Retrieval query", run.retrievalQuery ?? "—")
                info("Rewritten query", run.rewrittenQuery ?? "—")
                info("Retrieved chunks", "\(run.retrievalResultCount)")

                if let generationContext = run.generationContext, !generationContext.isEmpty {
                    Text("Shared Retrieval Context")
                        .font(.headline)
                    Text(generationContext)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                ForEach(Array(run.attempts.enumerated()), id: \.element.id) { _, attempt in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(attempt.backend.title)
                                .font(.headline)
                            Spacer()
                            Text(attempt.model)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 12) {
                            metric("gen", "\(attempt.generationLatencyMs) ms")
                            metric("pipe", "\(attempt.pipelineLatencyMs) ms")
                            metric("tok", "\(attempt.totalTokens)")
                            metric("ok", attempt.succeeded ? "yes" : "no")
                        }
                        .font(.caption.monospacedDigit())

                        Text(attempt.answer ?? attempt.errorSummary ?? "—")
                            .textSelection(.enabled)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Manual Evaluation")
                        .font(.headline)

                    Picker("Preferred answer", selection: $selectedBackend) {
                        Text("No verdict").tag(Optional<RAGGenerationBackend>.none)
                        ForEach(RAGGenerationBackend.allCases, id: \.id) { backend in
                            Text(backend.title).tag(backend as RAGGenerationBackend?)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextEditor(text: $notes)
                        .frame(minHeight: 100, maxHeight: 140)
                        .padding(8)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    Button("Save Evaluation") {
                        save()
                    }
                    .buttonStyle(.borderedProminent)

                    if let saveMessage {
                        Text(saveMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("RAG Compare")
        .onAppear {
            selectedBackend = run.preferredBackend
            notes = run.notes ?? ""
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
        }
    }

    private func save() {
        do {
            var chat = try store.loadChat(id: chatId)
            guard let index = chat.ragComparisonRuns.firstIndex(where: { $0.id == run.id }) else { return }
            chat.ragComparisonRuns[index].preferredBackend = selectedBackend
            let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            chat.ragComparisonRuns[index].notes = trimmed.isEmpty ? nil : trimmed
            chat.updatedAt = Date()
            try store.save(chat: chat)
            NotificationCenter.default.post(name: .chatUpdated, object: chat.id)
            saveMessage = "Saved."
        } catch {
            saveMessage = "Failed to save."
        }
    }
}

private struct PromptInspectorSheetState: Identifiable {
    let id = UUID()
    let payload: (full: PromptSnapshot, compressed: PromptSnapshot, requestID: UUID)
}

struct ComparisonEntryDetailView: View {
    let entry: BenchmarkEntry
    @State private var isShowingPromptInspector: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(entry.mode == .fullHistory ? "Mode: Full History" : "Mode: Compressed")
                    .font(.headline)

                if entry.fullSnapshot != nil && entry.compressedSnapshot != nil {
                    Button("Inspect Prompt") {
                        isShowingPromptInspector = true
                    }
                    .buttonStyle(.borderedProminent)
                }

                info("Model", entry.model)
                info("Latency", "\(entry.latencyMs) ms")
                info("Input tokens", "\(entry.inputTokens)")
                info("Output tokens", "\(entry.outputTokens)")
                info("Total tokens", "\(entry.totalTokens)")
                info("Payload messages", "\(entry.payloadMessageCount)")
                info("Summary blocks used", "\(entry.summaryBlocksUsed)")

                Text("Prompt")
                    .font(.headline)
                Text(entry.promptText)
                    .textSelection(.enabled)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                Text("Response")
                    .font(.headline)
                Text(entry.responseText ?? entry.errorDescription ?? "—")
                    .textSelection(.enabled)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .padding()
        }
        .navigationTitle("Comparison Detail")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isShowingPromptInspector) {
            if let fullSnapshot = entry.fullSnapshot,
               let compressedSnapshot = entry.compressedSnapshot {
                PromptComparisonScreen(
                    fullSnapshot: fullSnapshot,
                    compressedSnapshot: compressedSnapshot,
                    chatId: entry.chatId,
                    requestId: entry.id
                )
                .ignoresSafeArea()
            }
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.body.monospacedDigit())
        }
    }
}
