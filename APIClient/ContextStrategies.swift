import Foundation

enum ContextStrategyKind: String, Codable, CaseIterable, Identifiable {
    case slidingWindow
    case facts
    case branching

    var id: String { rawValue }

    var title: String {
        switch self {
        case .slidingWindow:
            return "Sliding Window"
        case .facts:
            return "Sticky Facts"
        case .branching:
            return "Branching"
        }
    }
}

struct BuiltContextDebug {
    let strategy: ContextStrategyKind
    let windowSize: Int
    let branchId: UUID?
    let checkpointCount: Int
    let factsCount: Int
    let messagesInPayload: Int
}

struct BuiltContext {
    let systemParts: [String]
    let messages: [Message]
    let debug: BuiltContextDebug
}

struct FactsMemory: Codable {
    var facts: [String: String]
    var updatedAt: Date

    init(facts: [String: String] = [:], updatedAt: Date = Date()) {
        self.facts = facts
        self.updatedAt = updatedAt
    }
}

struct MessageNode: Codable, Identifiable {
    let id: UUID
    let parentId: UUID?
    let message: Message
}

struct BranchState: Codable, Identifiable {
    let id: UUID
    var name: String
    var headNodeId: UUID?
    let createdAt: Date
    var updatedAt: Date
}

struct BranchConversationState: Codable {
    var nodes: [UUID: MessageNode]
    var branches: [UUID: BranchState]
    var currentBranchId: UUID
    var checkpoints: [UUID: UUID] // checkpointId -> nodeId
}

protocol ContextStrategy {
    var kind: ContextStrategyKind { get }
    func buildContext(conversation: Chat, windowSize: Int) -> BuiltContext
    func onUserMessage(
        message: Message,
        conversation: inout Chat,
        client: any LLMClient,
        apiKey: String?,
        options: Options
    ) async
}

struct SlidingWindowContextStrategy: ContextStrategy {
    let kind: ContextStrategyKind = .slidingWindow

    func buildContext(conversation: Chat, windowSize: Int) -> BuiltContext {
        let safeN = max(1, windowSize)
        let tail = Array(conversation.messages.suffix(safeN))
        let systemParts = conversation.baseSystemParts()

        return BuiltContext(
            systemParts: systemParts,
            messages: tail,
            debug: BuiltContextDebug(
                strategy: kind,
                windowSize: safeN,
                branchId: nil,
                checkpointCount: 0,
                factsCount: 0,
                messagesInPayload: tail.count
            )
        )
    }

    func onUserMessage(
        message: Message,
        conversation: inout Chat,
        client: any LLMClient,
        apiKey: String?,
        options: Options
    ) async {}
}

struct FactsContextStrategy: ContextStrategy {
    let kind: ContextStrategyKind = .facts

    func buildContext(conversation: Chat, windowSize: Int) -> BuiltContext {
        let safeN = max(1, windowSize)
        let tail = Array(conversation.messages.suffix(safeN))
        let memory = conversation.factsMemory ?? FactsMemory()
        let factsText = renderFacts(memory.facts)

        var systemParts = conversation.baseSystemParts()
        if !factsText.isEmpty {
            systemParts.append("FACTS MEMORY (key-value):\n\(factsText)")
        }

        return BuiltContext(
            systemParts: systemParts,
            messages: tail,
            debug: BuiltContextDebug(
                strategy: kind,
                windowSize: safeN,
                branchId: nil,
                checkpointCount: 0,
                factsCount: memory.facts.count,
                messagesInPayload: tail.count
            )
        )
    }

    func onUserMessage(
        message: Message,
        conversation: inout Chat,
        client: any LLMClient,
        apiKey: String?,
        options: Options
    ) async {
        guard let apiKey, !apiKey.isEmpty else { return }
        guard message.role == .user else { return }

        do {
            let updatedFacts = try await FactsMemoryUpdater().updateFacts(
                currentFacts: conversation.factsMemory?.facts ?? [:],
                latestUserMessage: message.content,
                latestAssistantMessage: conversation.messages.last(where: { $0.role == .assistant })?.content,
                client: client,
                apiKey: apiKey,
                model: AppSettings.summaryModel(),
                maxTokens: 300,
                baseOptions: options
            )
            let existingFacts = conversation.factsMemory?.facts ?? [:]
            var mergedFacts = existingFacts
            for (key, value) in updatedFacts {
                let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedKey.isEmpty, !trimmedValue.isEmpty else { continue }
                mergedFacts[trimmedKey] = trimmedValue
            }
            conversation.factsMemory = FactsMemory(facts: mergedFacts, updatedAt: Date())
        } catch {
            print("⚠️ Facts update failed for chat=\(conversation.id.uuidString): \(error)")
        }
    }

    private func renderFacts(_ facts: [String: String]) -> String {
        guard !facts.isEmpty else { return "" }
        let sorted = facts.keys.sorted()
        return sorted.map { key in
            "\(key): \(facts[key] ?? "")"
        }.joined(separator: "\n")
    }
}

struct BranchingContextStrategy: ContextStrategy {
    let kind: ContextStrategyKind = .branching

    func buildContext(conversation: Chat, windowSize: Int) -> BuiltContext {
        var conversation = conversation
        conversation.ensureBranchStateInitialized()
        let safeN = max(1, windowSize)
        let branchMessages = conversation.currentBranchMessages()
        let tail = Array(branchMessages.suffix(safeN))
        let state = conversation.branchState

        return BuiltContext(
            systemParts: conversation.baseSystemParts(),
            messages: tail,
            debug: BuiltContextDebug(
                strategy: kind,
                windowSize: safeN,
                branchId: state?.currentBranchId,
                checkpointCount: state?.checkpoints.count ?? 0,
                factsCount: conversation.factsMemory?.facts.count ?? 0,
                messagesInPayload: tail.count
            )
        )
    }

    func onUserMessage(
        message: Message,
        conversation: inout Chat,
        client: any LLMClient,
        apiKey: String?,
        options: Options
    ) async {}
}

enum ContextStrategyFactory {
    static func make(kind: ContextStrategyKind) -> any ContextStrategy {
        switch kind {
        case .slidingWindow:
            return SlidingWindowContextStrategy()
        case .facts:
            return FactsContextStrategy()
        case .branching:
            return BranchingContextStrategy()
        }
    }
}

extension Chat {
    func baseSystemParts() -> [String] {
        let trimmedInstructions = systemInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInstructions.isEmpty else { return [] }
        return [trimmedInstructions]
    }

    mutating func ensureBranchStateInitialized() {
        if branchState != nil {
            return
        }

        let branchId = UUID()
        var nodes: [UUID: MessageNode] = [:]
        var parentId: UUID?

        for message in messages {
            let node = MessageNode(id: UUID(), parentId: parentId, message: message)
            nodes[node.id] = node
            parentId = node.id
        }

        let branch = BranchState(
            id: branchId,
            name: "Main",
            headNodeId: parentId,
            createdAt: Date(),
            updatedAt: Date()
        )

        branchState = BranchConversationState(
            nodes: nodes,
            branches: [branchId: branch],
            currentBranchId: branchId,
            checkpoints: [:]
        )
    }

    mutating func appendMessageUsingCurrentStrategy(_ message: Message, strategy: ContextStrategyKind) {
        switch strategy {
        case .branching:
            ensureBranchStateInitialized()
            guard var state = branchState, var branch = state.branches[state.currentBranchId] else {
                messages.append(message)
                return
            }

            let node = MessageNode(id: UUID(), parentId: branch.headNodeId, message: message)
            state.nodes[node.id] = node
            branch.headNodeId = node.id
            branch.updatedAt = Date()
            state.branches[branch.id] = branch
            branchState = state
            messages = currentBranchMessages()
        case .slidingWindow, .facts:
            messages.append(message)
        }
    }

    func currentBranchMessages() -> [Message] {
        guard let state = branchState,
              let branch = state.branches[state.currentBranchId] else {
            return messages
        }

        var chain: [Message] = []
        var currentId = branch.headNodeId
        var guardCounter = 0

        while let nodeId = currentId, guardCounter < 50_000 {
            guardCounter += 1
            guard let node = state.nodes[nodeId] else { break }
            chain.append(node.message)
            currentId = node.parentId
        }

        return chain.reversed()
    }

    mutating func createCheckpoint() -> UUID? {
        ensureBranchStateInitialized()
        guard var state = branchState,
              let branch = state.branches[state.currentBranchId],
              let head = branch.headNodeId else {
            return nil
        }

        let checkpointId = UUID()
        state.checkpoints[checkpointId] = head
        branchState = state
        return checkpointId
    }

    mutating func createBranchFromCheckpoint(checkpointId: UUID, name: String) -> UUID? {
        ensureBranchStateInitialized()
        guard var state = branchState,
              let head = state.checkpoints[checkpointId] else {
            return nil
        }

        let newBranchId = UUID()
        let branch = BranchState(
            id: newBranchId,
            name: name,
            headNodeId: head,
            createdAt: Date(),
            updatedAt: Date()
        )
        state.branches[newBranchId] = branch
        branchState = state
        return newBranchId
    }

    mutating func switchBranch(_ branchId: UUID) -> Bool {
        ensureBranchStateInitialized()
        guard var state = branchState,
              state.branches[branchId] != nil else {
            return false
        }
        state.currentBranchId = branchId
        branchState = state
        messages = currentBranchMessages()
        return true
    }

    func branchSummaries() -> [BranchState] {
        guard let state = branchState else { return [] }
        return state.branches.values.sorted { $0.createdAt < $1.createdAt }
    }
}

private struct FactsMemoryUpdatePayload: Decodable {
    let facts: [String: String]
}

private struct FactsMemoryUpdater {
    func updateFacts(
        currentFacts: [String: String],
        latestUserMessage: String,
        latestAssistantMessage: String?,
        client: any LLMClient,
        apiKey: String,
        model: String,
        maxTokens: Int,
        baseOptions: Options
    ) async throws -> [String: String] {
        let system = """
You update key-value memory for an ongoing chat.
Return STRICT JSON only:
{"facts":{"key":"value"}}
Keep useful stable facts, user goals, constraints, preferences, decisions.
No markdown. No explanations.
"""

        let factsJSON = try prettyJSON(currentFacts)
        var user = """
Current facts JSON:
\(factsJSON)

Latest user message:
\(latestUserMessage)
"""
        if let latestAssistantMessage, !latestAssistantMessage.isEmpty {
            user += "\n\nLatest assistant message:\n\(latestAssistantMessage)"
        }

        let response = try await client.sendConversation(
            messages: [
                Message(role: .system, content: system),
                Message(role: .user, content: user)
            ],
            apiKey: apiKey,
            model: model,
            options: Options(
                format: .plainText,
                maxOutputTokens: maxTokens,
                stopMarker: nil,
                instructions: baseOptions.instructions,
                temperature: 0
            )
        )

        guard let payload = parseFactsPayload(response.text) else {
            throw OpenAIClientError.decodingFailed
        }
        return payload.facts
    }

    private func parseFactsPayload(_ text: String) -> FactsMemoryUpdatePayload? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}") else {
            return nil
        }
        let json = String(text[start...end])
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(FactsMemoryUpdatePayload.self, from: data)
    }

    private func prettyJSON(_ facts: [String: String]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: facts, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}
