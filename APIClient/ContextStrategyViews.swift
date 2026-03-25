import SwiftUI

struct FactsMemoryView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    @State private var facts: [(String, String)] = []
    @State private var updatedAt: Date?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section("Facts") {
                if facts.isEmpty {
                    Text("No facts yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(facts.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.0)
                                .font(.subheadline.weight(.semibold))
                            Text(item.1)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
            }

            Section("Updated") {
                Text(updatedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Facts Memory")
        .onAppear(perform: load)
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
            let chat = try store.loadChat(id: chatId)
            let agent = ChatAgent(
                chat: chat,
                store: store,
                client: client,
                apiKeyProvider: { keychain.readKey() }
            )
            facts = agent.factsList()
            updatedAt = chat.factsMemory?.updatedAt
        } catch {
            errorMessage = "Failed to load facts."
        }
    }
}

struct BranchingControlView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    @State private var agent: ChatAgent?
    @State private var branches: [BranchState] = []
    @State private var checkpoints: [(UUID, UUID)] = []
    @State private var errorMessage: String?
    @State private var branchName: String = ""
    @State private var selectedCheckpointID: UUID?

    var body: some View {
        List {
            Section("Actions") {
                Button("Create checkpoint") {
                    createCheckpoint()
                }
                .buttonStyle(.borderedProminent)

                TextField("New branch name (optional)", text: $branchName)

                if checkpoints.isEmpty {
                    Text("No checkpoints yet. Create one first.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Checkpoint", selection: Binding(
                        get: { selectedCheckpointID ?? checkpoints.last?.0 ?? UUID() },
                        set: { selectedCheckpointID = $0 }
                    )) {
                        ForEach(checkpoints, id: \.0) { checkpoint in
                            Text(shortCheckpointTitle(checkpoint.0)).tag(checkpoint.0)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Button("Create branch from checkpoint") {
                    createBranchFromSelectedCheckpoint()
                }
                .buttonStyle(.borderedProminent)
                .disabled(checkpoints.isEmpty)
            }

            Section("Branches") {
                if branches.isEmpty {
                    Text("No branches")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(branches) { branch in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(branch.name)
                                Text(branch.id.uuidString)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if branch.id == agent?.currentBranchId {
                                Text("Current")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)
                            } else {
                                Button("Switch") {
                                    switchBranch(branch.id)
                                }
                            }
                        }
                    }
                    if branches.count < 2 {
                        Text("Switch is available after you create at least one additional branch.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Checkpoints") {
                if checkpoints.isEmpty {
                    Text("No checkpoints")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(checkpoints.enumerated()), id: \.offset) { index, checkpoint in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Checkpoint #\(index + 1)")
                            Text("id: \(checkpoint.0.uuidString)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Branching")
        .onAppear(perform: load)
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
            let chat = try store.loadChat(id: chatId)
            let loaded = ChatAgent(
                chat: chat,
                store: store,
                client: client,
                apiKeyProvider: { keychain.readKey() }
            )
            try loaded.initializeBranchingIfNeeded()
            agent = loaded
            branches = loaded.branches
            checkpoints = loaded.listCheckpoints()
            selectedCheckpointID = checkpoints.last?.0
        } catch {
            errorMessage = "Failed to load branches."
        }
    }

    private func createCheckpoint() {
        guard let agent else { return }
        do {
            _ = try agent.createCheckpoint()
            branches = agent.branches
            checkpoints = agent.listCheckpoints()
            selectedCheckpointID = checkpoints.last?.0
        } catch {
            errorMessage = "Failed to create checkpoint."
        }
    }

    private func createBranchFromSelectedCheckpoint() {
        guard let agent else { return }
        let checkpoint = selectedCheckpointID ?? checkpoints.last?.0
        guard let checkpoint else { return }
        do {
            let trimmedName = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackName = "Branch \(agent.branches.count + 1)"
            let name = trimmedName.isEmpty ? fallbackName : trimmedName
            _ = try agent.createBranchFromCheckpoint(checkpointId: checkpoint, name: name)
            branchName = ""
            branches = agent.branches
            checkpoints = agent.listCheckpoints()
            selectedCheckpointID = checkpoints.last?.0
        } catch {
            errorMessage = "Failed to create branch."
        }
    }

    private func switchBranch(_ branchId: UUID) {
        guard let agent else { return }
        do {
            _ = try agent.switchBranch(branchId)
            branches = agent.branches
            checkpoints = agent.listCheckpoints()
            selectedCheckpointID = checkpoints.last?.0
        } catch {
            errorMessage = "Failed to switch branch."
        }
    }

    private func shortCheckpointTitle(_ id: UUID) -> String {
        "Checkpoint \(id.uuidString.prefix(8))"
    }
}

struct StrategyBenchmarkView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    @State private var agent: ChatAgent?
    @State private var isRunning: Bool = false
    @State private var results: [StrategyBenchmarkResult] = []
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 12) {
            Button {
                Task { await run() }
            } label: {
                HStack {
                    Spacer()
                    Text("Run 12-step benchmark")
                        .fontWeight(.semibold)
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isRunning || agent == nil)

            if isRunning {
                ProgressView("Running benchmark...")
            }

            List(results) { result in
                NavigationLink {
                    StrategyBenchmarkDetailView(result: result)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(result.strategy.title)
                            .font(.headline)
                        Text("tokens: \(result.totalTokens) (in \(result.totalInputTokens) / out \(result.totalOutputTokens))")
                            .font(.caption.monospacedDigit())
                        Text("cost: \(result.totalCostUSD.map { String(format: "$%.6f", $0) } ?? "—")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(result.finalResponseStep12?.components(separatedBy: .newlines).first ?? "No final response")
                            .font(.subheadline)
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.plain)
        }
        .padding()
        .navigationTitle("Strategy Benchmark")
        .onAppear(perform: load)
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
            let chat = try store.loadChat(id: chatId)
            agent = ChatAgent(
                chat: chat,
                store: store,
                client: client,
                apiKeyProvider: { keychain.readKey() }
            )
        } catch {
            errorMessage = "Failed to load benchmark context."
        }
    }

    private func run() async {
        guard let agent else { return }
        isRunning = true
        results = await agent.runStrategyBenchmarkScenario()
        isRunning = false
    }
}

struct StrategyBenchmarkDetailView: View {
    let result: StrategyBenchmarkResult

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(result.strategy.title)
                    .font(.title3.weight(.semibold))
                Text("Model: \(result.model)")
                    .foregroundStyle(.secondary)
                Text("Input: \(result.totalInputTokens)")
                Text("Output: \(result.totalOutputTokens)")
                Text("Total: \(result.totalTokens)")
                Text("Cost: \(result.totalCostUSD.map { String(format: "$%.6f", $0) } ?? "—")")

                if !result.errors.isEmpty {
                    Text("Errors")
                        .font(.headline)
                    Text(result.errors.joined(separator: "\n"))
                        .textSelection(.enabled)
                        .foregroundStyle(.red)
                }

                Text("Step 10 response")
                    .font(.headline)
                Text(result.finalResponseStep10 ?? "—")
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                Text("Step 12 response")
                    .font(.headline)
                Text(result.finalResponseStep12 ?? "—")
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .padding()
        }
        .navigationTitle("Benchmark Detail")
        .navigationBarTitleDisplayMode(.inline)
    }
}
