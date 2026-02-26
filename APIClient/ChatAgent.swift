import Foundation

struct AgentResponse {
    let fullText: String
    let usageTokens: OpenAIResponse.Usage
    let modelId: String
    let turn: TurnRecord
}

enum OverflowHandling {
    case blockBeforeSend
    case allowSendToShowBreak
}

final class ChatAgent {
    private enum Constants {
        static let maxHistoryMessages = 40
    }

    private(set) var chat: Chat
    private var state = AgentState()

    private let store: any ChatStoreProtocol
    private let client: OpenAIClient
    private let apiKeyProvider: () -> String?
    private let remoteTokenCounter: RemoteTokenCounter
    private let localTokenCounter: LocalTokenCounter

    var id: UUID { chat.id }
    var title: String { chat.title }
    var createdAt: Date { chat.createdAt }
    var updatedAt: Date { chat.updatedAt }
    var systemInstructions: String { chat.systemInstructions }
    var messages: [Message] { chat.messages }
    var turns: [TurnRecord] { chat.turns }

    init(
        chat: Chat,
        store: any ChatStoreProtocol,
        client: OpenAIClient,
        apiKeyProvider: @escaping () -> String?
    ) {
        self.chat = chat
        self.store = store
        self.client = client
        self.apiKeyProvider = apiKeyProvider
        self.remoteTokenCounter = RemoteTokenCounter(client: client, apiKeyProvider: apiKeyProvider)
        self.localTokenCounter = LocalTokenCounter()
    }

    func send(userText: String, overflowHandling: OverflowHandling? = nil) async throws -> AgentResponse {
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OpenAIClientError.requestFailed
        }

        let selectedModel = OpenAIModel(rawValue: UserDefaults.standard.string(forKey: AISettingsKeys.model) ?? "") ?? .gpt52
        let modelName = selectedModel.rawValue
        let options = buildOptionsFromSettings()
        let effectiveOverflowHandling = overflowHandling ?? appOverflowHandlingSetting()

        let mode = tokenCountModeFromSettings()
        let counter: any TokenCounter = mode == .remotePreflight ? remoteTokenCounter : localTokenCounter

        let userMessage = Message(role: .user, content: trimmed)
        let historyMessages = buildHistoryMessagesWithoutSystem()
        let fullPayloadMessages = buildPayloadMessages(adding: userMessage)

        let contextLimit = ModelCatalog.contextLimit(for: modelName)
        let preflightCounter = counterForPlanner(counter: counter, mode: mode)
        let plan = try await AgentPreflightPlanner.plan(
            counter: preflightCounter,
            modelName: modelName,
            userInput: TokenCountRequestInput(
                input: .conversation(OpenAIClient.makeAPIInputMessages(from: [userMessage])),
                instructions: nil
            ),
            historyInput: TokenCountRequestInput(
                input: .conversation(OpenAIClient.makeAPIInputMessages(from: historyMessages)),
                instructions: nil
            ),
            fullInput: TokenCountRequestInput(
                input: .conversation(OpenAIClient.makeAPIInputMessages(from: fullPayloadMessages)),
                instructions: options.instructions
            ),
            modelContextLimit: contextLimit
        )
        let userMessageTokens = plan.userMessageTokens
        let historyTokens = plan.historyTokens
        let plannedInputTokens = plan.plannedInputTokens
        let overflowPlanned = plan.overflowPlanned
        let systemTokens = await preflightSystemTokens(
            using: preflightCounter,
            modelName: modelName,
            systemMessageText: chat.systemInstructions,
            instructions: options.instructions,
            userTokens: userMessageTokens,
            historyTokens: historyTokens,
            plannedInputTokens: plannedInputTokens
        )
        let requestInputDump = makeRequestInputDump(
            modelName: modelName,
            instructions: options.instructions,
            messages: fullPayloadMessages
        )

        let timestamp = Date()

        if AgentPreflightPlanner.shouldBlock(overflowPlanned: overflowPlanned, handling: effectiveOverflowHandling) {
            let description = "Planned input tokens \(plannedInputTokens) exceed model context limit \(contextLimit ?? -1)."
            let metrics = metricsForBlockedOverflow(
                userMessageTokens: userMessageTokens,
                historyTokens: historyTokens,
                systemTokens: systemTokens,
                plannedInputTokens: plannedInputTokens,
                modelName: modelName,
                mode: mode,
                timestamp: timestamp,
                description: description
            )

            let turn = TurnRecord(
                userText: trimmed,
                requestInputDump: requestInputDump,
                responseText: nil,
                rawError: description,
                metrics: metrics
            )
            chat.turns.append(turn)
            chat.updatedAt = Date()
            try store.save(chat: chat)
            printLog(for: turn)

            throw OpenAIClientError.apiError("Context limit exceeded before send: \(plannedInputTokens)/\(contextLimit ?? -1)")
        }

        let apiKey = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !apiKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }

        chat.messages.append(userMessage)
        updateTitleIfNeeded(from: trimmed)
        chat.updatedAt = Date()
        try store.save(chat: chat)

        let start = DispatchTime.now().uptimeNanoseconds

        do {
            let response = try await client.sendConversation(
                messages: fullPayloadMessages,
                apiKey: apiKey,
                model: modelName,
                options: options
            )

            let end = DispatchTime.now().uptimeNanoseconds
            let latencyMs = Int((end - start) / 1_000_000)

            let assistantMessage = Message(role: .assistant, content: response.text)
            chat.messages.append(assistantMessage)
            chat.updatedAt = Date()

            let costs = ModelCatalog.cost(
                inputTokens: response.usage.inputTokens,
                outputTokens: response.usage.outputTokens,
                modelName: modelName
            )

            let metrics = TurnMetrics(
                userMessageTokens: userMessageTokens,
                historyTokens: historyTokens,
                systemTokens: systemTokens,
                plannedInputTokens: plannedInputTokens,
                requestInputTokens: response.usage.inputTokens,
                responseOutputTokens: response.usage.outputTokens,
                totalTokens: response.usage.inputTokens + response.usage.outputTokens,
                costInput: costs?.input,
                costOutput: costs?.output,
                costTotal: costs?.total,
                modelName: modelName,
                tokenCountMode: mode.rawValue,
                isLocalEstimate: mode == .localEstimate,
                timestamp: timestamp,
                latencyMs: latencyMs,
                overflowPlanned: overflowPlanned,
                overflowError: false,
                errorDescription: nil
            )

            let turn = TurnRecord(
                userText: trimmed,
                requestInputDump: requestInputDump,
                responseText: response.text,
                rawError: nil,
                metrics: metrics
            )

            chat.turns.append(turn)
            try store.save(chat: chat)
            printLog(for: turn)

            return AgentResponse(
                fullText: response.text,
                usageTokens: response.usage,
                modelId: modelName,
                turn: turn
            )
        } catch {
            let end = DispatchTime.now().uptimeNanoseconds
            let latencyMs = Int((end - start) / 1_000_000)
            let errorText = (error as? OpenAIClientError)?.userMessage ?? error.localizedDescription
            let overflowError = isOverflowError(errorText)

            let costs = ModelCatalog.cost(
                inputTokens: plannedInputTokens,
                outputTokens: 0,
                modelName: modelName
            )

            let metrics = TurnMetrics(
                userMessageTokens: userMessageTokens,
                historyTokens: historyTokens,
                systemTokens: systemTokens,
                plannedInputTokens: plannedInputTokens,
                requestInputTokens: plannedInputTokens,
                responseOutputTokens: 0,
                totalTokens: plannedInputTokens,
                costInput: costs?.input,
                costOutput: costs?.output,
                costTotal: costs?.total,
                modelName: modelName,
                tokenCountMode: mode.rawValue,
                isLocalEstimate: mode == .localEstimate,
                timestamp: timestamp,
                latencyMs: latencyMs,
                overflowPlanned: overflowPlanned,
                overflowError: overflowError,
                errorDescription: errorText
            )

            let turn = TurnRecord(
                userText: trimmed,
                requestInputDump: requestInputDump,
                responseText: nil,
                rawError: errorText,
                metrics: metrics
            )
            chat.turns.append(turn)
            chat.updatedAt = Date()
            try? store.save(chat: chat)
            printLog(for: turn)

            throw error
        }
    }

    private func buildPayloadMessages(adding pendingUserMessage: Message?) -> [Message] {
        let trimmedInstructions = chat.systemInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        var history = chat.messages
        if let pendingUserMessage {
            history.append(pendingUserMessage)
        }
        let limitedHistory = Array(history.suffix(Constants.maxHistoryMessages))

        if trimmedInstructions.isEmpty {
            return limitedHistory
        }

        let systemMessage = Message(role: .system, content: trimmedInstructions)
        return [systemMessage] + limitedHistory
    }

    private func buildHistoryMessagesWithoutSystem() -> [Message] {
        Array(chat.messages.suffix(Constants.maxHistoryMessages))
    }

    private func updateTitleIfNeeded(from userText: String) {
        if chat.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chat.title == "New Chat" {
            let maxLength = 40
            let clean = userText.replacingOccurrences(of: "\n", with: " ")
            if clean.count <= maxLength {
                chat.title = clean
            } else {
                let index = clean.index(clean.startIndex, offsetBy: maxLength)
                chat.title = String(clean[..<index]) + "..."
            }
        }
    }

    private func buildOptionsFromSettings() -> Options {
        let maxTokens = AppSettings.maxOutputTokens()
        let stopMarker = AppSettings.stopMarker()
        let temperature = AppSettings.temperature()
        let preset = AppSettings.instructionPreset().instructionsString

        return Options(
            format: .plainText,
            maxOutputTokens: maxTokens,
            stopMarker: stopMarker,
            instructions: preset,
            temperature: temperature
        )
    }

    private func tokenCountModeFromSettings() -> TokenCountMode {
        switch AppSettings.tokenCounterMode() {
        case .remotePreflight:
            return .remotePreflight
        case .localEstimate:
            return .localEstimate
        }
    }

    private func appOverflowHandlingSetting() -> OverflowHandling {
        switch AppSettings.overflowSendMode() {
        case .blockBeforeSend:
            return .blockBeforeSend
        case .allowSendToShowBreak:
            return .allowSendToShowBreak
        }
    }

    private func counterForPlanner(
        counter: any TokenCounter,
        mode: TokenCountMode
    ) -> any TokenCounter {
        FallbackTokenCounter(primary: counter, fallback: remoteTokenCounter, mode: mode)
    }

    private func makeRequestInputDump(modelName: String, instructions: String?, messages: [Message]) -> String {
        struct RequestDump: Encodable {
            let model: String
            let instructions: String?
            let input: [OpenAIClient.APIInputMessage]
        }

        let dump = RequestDump(
            model: modelName,
            instructions: instructions,
            input: OpenAIClient.makeAPIInputMessages(from: messages)
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        guard let data = try? encoder.encode(dump),
              let text = String(data: data, encoding: .utf8) else {
            return "<failed to render request input>"
        }

        return text
    }

    private func metricsForBlockedOverflow(
        userMessageTokens: Int,
        historyTokens: Int,
        systemTokens: Int?,
        plannedInputTokens: Int,
        modelName: String,
        mode: TokenCountMode,
        timestamp: Date,
        description: String
    ) -> TurnMetrics {
        let costs = ModelCatalog.cost(inputTokens: plannedInputTokens, outputTokens: 0, modelName: modelName)

        return TurnMetrics(
            userMessageTokens: userMessageTokens,
            historyTokens: historyTokens,
            systemTokens: systemTokens,
            plannedInputTokens: plannedInputTokens,
            requestInputTokens: plannedInputTokens,
            responseOutputTokens: 0,
            totalTokens: plannedInputTokens,
            costInput: costs?.input,
            costOutput: costs?.output,
            costTotal: costs?.total,
            modelName: modelName,
            tokenCountMode: mode.rawValue,
            isLocalEstimate: mode == .localEstimate,
            timestamp: timestamp,
            latencyMs: 0,
            overflowPlanned: true,
            overflowError: false,
            errorDescription: description
        )
    }

    private func isOverflowError(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return lowered.contains("context") || lowered.contains("maximum context") || lowered.contains("token")
    }

    private func printLog(for turn: TurnRecord) {
        state.turnNumber += 1

        let metrics = turn.metrics

        let entry = AgentLogEntry(
            turnNumber: state.turnNumber,
            metrics: metrics,
            systemInstructionTokens: metrics.systemTokens
        )

        if AppSettings.verboseLogging() {
            print(AgentLogFormatter.verboseBlock(entry))
        } else {
            print(AgentLogFormatter.shortLine(entry))
        }

    }

    private func preflightSystemTokens(
        using counter: any TokenCounter,
        modelName: String,
        systemMessageText: String,
        instructions: String?,
        userTokens: Int,
        historyTokens: Int,
        plannedInputTokens: Int
    ) async -> Int? {
        let trimmedSystem = systemMessageText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInstructions = instructions?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if trimmedSystem.isEmpty && trimmedInstructions.isEmpty {
            return 0
        }

        // When only top-level instructions are used, tokenization-only call cannot be made safely with empty input.
        if trimmedSystem.isEmpty && !trimmedInstructions.isEmpty {
            logSystemTokenWarning("system token split is unknown: only top-level instructions are present.")
            return nil
        }

        let systemMessage = Message(role: .system, content: trimmedSystem)
        let systemInput = TokenCountRequestInput(
            input: .conversation(OpenAIClient.makeAPIInputMessages(from: [systemMessage])),
            instructions: trimmedInstructions.isEmpty ? nil : trimmedInstructions
        )

        do {
            let counted = try await counter.countTokens(model: modelName, input: systemInput)
            guard counted >= 0 else {
                logSystemTokenWarning("system token split is negative (\(counted)).")
                return nil
            }

            let sum = userTokens + historyTokens + counted
            guard sum == plannedInputTokens else {
                logSystemTokenWarning("token split mismatch: planned=\(plannedInputTokens), sum=\(sum). system is marked unknown.")
                return nil
            }

            return counted
        } catch {
            logSystemTokenWarning("system token split failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func logSystemTokenWarning(_ text: String) {
        assertionFailure(text)
        print("⚠️ Agent warning: \(text)")
    }
}

private struct AgentState {
    var turnNumber: Int = 0
}

private struct FallbackTokenCounter: TokenCounter {
    let primary: any TokenCounter
    let fallback: RemoteTokenCounter
    let mode: TokenCountMode

    func countTokens(model: String, input: Any) async throws -> Int {
        do {
            return try await primary.countTokens(model: model, input: input)
        } catch {
            if mode == .localEstimate {
                return try await fallback.countTokens(model: model, input: input)
            }
            throw error
        }
    }
}
