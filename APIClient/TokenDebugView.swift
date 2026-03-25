import SwiftUI
import UIKit

struct TokenDebugView: View {
    let store: any ChatStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging

    @State private var isRunning: Bool = false
    @State private var statusText: String = ""
    @State private var turns: [TurnRecord] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Token Debug / Benchmark")
                    .font(.headline)

                HStack(spacing: 8) {
                    scenarioButton("Short dialog") {
                        await runShortScenario()
                    }
                    scenarioButton("Long dialog") {
                        await runLongScenario()
                    }
                    scenarioButton("Overflow dialog") {
                        await runOverflowScenario()
                    }
                }

                if isRunning {
                    ProgressView("Running...")
                }

                if !statusText.isEmpty {
                    Text(statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if !turns.isEmpty {
                    tableView
                }
            }
            .padding()
        }
        .navigationTitle("Token Debug")
    }

    private var tableView: some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    tableHeader("#", width: 36)
                    tableHeader("Model", width: 110)
                    tableHeader("Latency", width: 80)
                    tableHeader("User", width: 64)
                    tableHeader("History", width: 76)
                    tableHeader("Input", width: 64)
                    tableHeader("Output", width: 72)
                    tableHeader("Total", width: 64)
                    tableHeader("Cost", width: 90)
                    tableHeader("Status", width: 130)
                }

                ForEach(Array(turns.enumerated()), id: \.element.id) { index, turn in
                    NavigationLink {
                        TurnRecordDetailView(turn: turn, index: index + 1)
                    } label: {
                        HStack(spacing: 12) {
                            tableCell("\(index + 1)", width: 36)
                            tableCell(turn.metrics.modelName, width: 110)
                            tableCell("\(turn.metrics.latencyMs) ms", width: 80)
                            tableCell("\(turn.metrics.userMessageTokens)", width: 64)
                            tableCell("\(turn.metrics.historyTokens)", width: 76)
                            tableCell("\(turn.metrics.requestInputTokens)", width: 64)
                            tableCell("\(turn.metrics.responseOutputTokens)", width: 72)
                            tableCell("\(turn.metrics.totalTokens)", width: 64)
                            tableCell(costString(turn.metrics.costTotal), width: 90)
                            tableCell(statusString(turn.metrics), width: 130)
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .bottom) {
                        Divider()
                    }
                }
            }
        }
    }

    private func scenarioButton(_ title: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            Text(title)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(isRunning)
    }

    private func tableHeader(_ title: String, width: CGFloat) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: width, alignment: .leading)
    }

    private func tableCell(_ text: String, width: CGFloat) -> some View {
        Text(text)
            .font(.subheadline.monospacedDigit())
            .frame(width: width, alignment: .leading)
    }

    private func costString(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "$%.6f", value)
    }

    private func statusString(_ metrics: TurnMetrics) -> String {
        if metrics.overflowError {
            return "Overflow error"
        }
        if metrics.overflowPlanned {
            return "Planned overflow"
        }
        return "OK"
    }

    private func makeAgent(for chat: Chat) -> ChatAgent {
        ChatAgent(
            chat: chat,
            store: store,
            client: client,
            apiKeyProvider: { keychain.readKey() }
        )
    }

    private func runShortScenario() async {
        await runScenario(status: "Short dialog completed") { agent in
            let inputs = [
                "Привет! Коротко объясни, что такое REST API.",
                "Теперь перечисли 3 плюса и 3 минуса.",
                "Сделай итог в одной фразе."
            ]

            for text in inputs {
                _ = try await agent.send(userText: text)
            }
        }
    }

    private func runLongScenario() async {
        await runScenario(status: "Long dialog completed") { agent in
            for idx in 1...8 {
                let text = "Шаг \(idx). " + longText(words: 260)
                _ = try await agent.send(userText: text)
            }
        }
    }

    private func runOverflowScenario() async {
        await runScenario(status: "Overflow scenario completed") { agent in
            let seed = "История для разгона токенов. " + longText(words: 220)
            _ = try await agent.send(userText: seed)
            _ = try await agent.send(userText: seed)

            let overflowText = "Сгенерируй подробный ответ. " + longText(words: 9_000)

            do {
                _ = try await agent.send(userText: overflowText, overflowHandling: .blockBeforeSend)
            } catch {
                // Expected for blockBeforeSend flow.
            }

            do {
                _ = try await agent.send(userText: overflowText, overflowHandling: .allowSendToShowBreak)
            } catch {
                // Expected for API overflow demo.
            }
        }
    }

    private func runScenario(
        status: String,
        action: @escaping (ChatAgent) async throws -> Void
    ) async {
        isRunning = true
        turns = []
        statusText = ""
        var scenarioChatID: UUID?

        do {
            let chat = try store.createChat(systemInstructions: "Ты помощник для технического анализа токенов.", projectId: nil)
            scenarioChatID = chat.id
            let agent = makeAgent(for: chat)
            try await action(agent)
            turns = agent.turns
            statusText = status
        } catch let error as OpenAIClientError {
            statusText = "Error: \(error.userMessage)"
            if let scenarioChatID,
               let loaded = try? store.loadChat(id: scenarioChatID) {
                turns = loaded.turns
            }
        } catch {
            statusText = "Error: Something went wrong."
            if let scenarioChatID,
               let loaded = try? store.loadChat(id: scenarioChatID) {
                turns = loaded.turns
            }
        }

        isRunning = false
    }

    private func longText(words: Int) -> String {
        let base = [
            "architecture", "latency", "context", "token", "history", "assistant", "prompt", "response", "cost", "benchmark"
        ]

        var result: [String] = []
        result.reserveCapacity(words)

        for idx in 0..<words {
            result.append(base[idx % base.count])
        }

        return result.joined(separator: " ")
    }
}

struct TurnRecordDetailView: View {
    let turn: TurnRecord
    let index: Int

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Turn #\(index)")
                    .font(.headline)

                metricBlock
                userInputBlock
                requestBlock
                responseBlock
                if let error = turn.rawError {
                    errorBlock(error)
                }
            }
            .padding()
        }
        .navigationTitle("Turn details")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var metricBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Usage & Cost")
                .font(.headline)

            metricRow("Model", turn.metrics.modelName)
            metricRow("Token mode", turn.metrics.tokenCountMode)
            metricRow("Latency", "\(turn.metrics.latencyMs) ms")
            metricRow("User tokens", "\(turn.metrics.userMessageTokens)")
            metricRow("History tokens", "\(turn.metrics.historyTokens)")
            metricRow("Planned input", "\(turn.metrics.plannedInputTokens)")
            metricRow("Request input", "\(turn.metrics.requestInputTokens)")
            metricRow("Response output", "\(turn.metrics.responseOutputTokens)")
            metricRow("Total", "\(turn.metrics.totalTokens)")
            metricRow("Cost input", cost(turn.metrics.costInput))
            metricRow("Cost output", cost(turn.metrics.costOutput))
            metricRow("Cost total", cost(turn.metrics.costTotal))
            metricRow("Overflow planned", turn.metrics.overflowPlanned ? "true" : "false")
            metricRow("Overflow error", turn.metrics.overflowError ? "true" : "false")
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var userInputBlock: some View {
        sectionWithCopy(title: "User message", text: turn.userText)
    }

    private var requestBlock: some View {
        sectionWithCopy(title: "Full request input", text: turn.requestInputDump)
    }

    private var responseBlock: some View {
        sectionWithCopy(title: "Full response", text: turn.responseText ?? "—")
    }

    private func errorBlock(_ error: String) -> some View {
        sectionWithCopy(title: "Raw error", text: error)
    }

    private func sectionWithCopy(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Button("Copy") {
                    UIPasteboard.general.string = text
                }
            }

            Text(text)
                .font(.body.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func metricRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.body.monospacedDigit())
        }
    }

    private func cost(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "$%.8f", value)
    }
}

struct TokenDebugView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            TokenDebugView(
                store: FileChatStore(),
                client: AppLLMClient(),
                keychain: KeychainManager()
            )
        }
    }
}
