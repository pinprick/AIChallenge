import SwiftUI

struct ContextComparisonView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    @State private var agent: ChatAgent?
    @State private var promptText: String = ""
    @State private var entries: [BenchmarkEntry] = []
    @State private var isRunning: Bool = false
    @State private var errorMessage: String?
    @State private var promptInspectorSheetState: PromptInspectorSheetState?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Run comparison on last user prompt")
                    .font(.headline)

                TextEditor(text: $promptText)
                    .frame(minHeight: 80, maxHeight: 140)
                    .padding(8)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                Button {
                    Task {
                        await runComparison()
                    }
                } label: {
                    HStack {
                        Spacer()
                        Text("Run Full vs Compressed")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRunning || agent == nil)

                Button {
                    inspectPrompt()
                } label: {
                    HStack {
                        Spacer()
                        Text("Inspect Prompt (Full vs Compressed)")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
                .buttonStyle(.bordered)
                .disabled(agent == nil)

                if isRunning {
                    ProgressView("Running comparison...")
                }

                if !entries.isEmpty {
                    Text("History")
                        .font(.headline)

                    ForEach(entries.sorted(by: { $0.createdAt > $1.createdAt })) { entry in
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

                        Divider()
                    }
                }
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
