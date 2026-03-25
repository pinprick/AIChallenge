import Foundation

enum ChatRequestMode: String, Codable {
    case fullHistory
    case compressed
}

struct SummaryBlock: Codable, Identifiable {
    let id: UUID
    let chatId: UUID
    let fromMessageIndex: Int
    let toMessageIndex: Int
    let summaryText: String
    let createdAt: Date
    let inputTokens: Int?
    let outputTokens: Int?
    let totalTokens: Int?
    let latencyMs: Int?

    init(
        id: UUID = UUID(),
        chatId: UUID,
        fromMessageIndex: Int,
        toMessageIndex: Int,
        summaryText: String,
        createdAt: Date = Date(),
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        totalTokens: Int? = nil,
        latencyMs: Int? = nil
    ) {
        self.id = id
        self.chatId = chatId
        self.fromMessageIndex = fromMessageIndex
        self.toMessageIndex = toMessageIndex
        self.summaryText = summaryText
        self.createdAt = createdAt
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.latencyMs = latencyMs
    }
}

struct BenchmarkEntry: Codable, Identifiable {
    let id: UUID
    let comparisonRunID: UUID
    let chatId: UUID
    let mode: ChatRequestMode
    let model: String
    let promptText: String
    let responseText: String?
    let inputTokens: Int
    let outputTokens: Int
    let totalTokens: Int
    let latencyMs: Int
    let payloadMessageCount: Int
    let summaryBlocksUsed: Int
    let createdAt: Date
    let errorDescription: String?
    let fullSnapshot: PromptSnapshot?
    let compressedSnapshot: PromptSnapshot?

    init(
        id: UUID = UUID(),
        comparisonRunID: UUID = UUID(),
        chatId: UUID,
        mode: ChatRequestMode,
        model: String,
        promptText: String,
        responseText: String?,
        inputTokens: Int,
        outputTokens: Int,
        totalTokens: Int,
        latencyMs: Int,
        payloadMessageCount: Int,
        summaryBlocksUsed: Int,
        createdAt: Date = Date(),
        errorDescription: String? = nil,
        fullSnapshot: PromptSnapshot? = nil,
        compressedSnapshot: PromptSnapshot? = nil
    ) {
        self.id = id
        self.comparisonRunID = comparisonRunID
        self.chatId = chatId
        self.mode = mode
        self.model = model
        self.promptText = promptText
        self.responseText = responseText
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.latencyMs = latencyMs
        self.payloadMessageCount = payloadMessageCount
        self.summaryBlocksUsed = summaryBlocksUsed
        self.createdAt = createdAt
        self.errorDescription = errorDescription
        self.fullSnapshot = fullSnapshot
        self.compressedSnapshot = compressedSnapshot
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case comparisonRunID
        case chatId
        case mode
        case model
        case promptText
        case responseText
        case inputTokens
        case outputTokens
        case totalTokens
        case latencyMs
        case payloadMessageCount
        case summaryBlocksUsed
        case createdAt
        case errorDescription
        case fullSnapshot
        case compressedSnapshot
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        comparisonRunID = try container.decodeIfPresent(UUID.self, forKey: .comparisonRunID) ?? UUID()
        chatId = try container.decode(UUID.self, forKey: .chatId)
        mode = try container.decode(ChatRequestMode.self, forKey: .mode)
        model = try container.decode(String.self, forKey: .model)
        promptText = try container.decode(String.self, forKey: .promptText)
        responseText = try container.decodeIfPresent(String.self, forKey: .responseText)
        inputTokens = try container.decode(Int.self, forKey: .inputTokens)
        outputTokens = try container.decode(Int.self, forKey: .outputTokens)
        totalTokens = try container.decode(Int.self, forKey: .totalTokens)
        latencyMs = try container.decode(Int.self, forKey: .latencyMs)
        payloadMessageCount = try container.decode(Int.self, forKey: .payloadMessageCount)
        summaryBlocksUsed = try container.decode(Int.self, forKey: .summaryBlocksUsed)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        errorDescription = try container.decodeIfPresent(String.self, forKey: .errorDescription)
        fullSnapshot = try container.decodeIfPresent(PromptSnapshot.self, forKey: .fullSnapshot)
        compressedSnapshot = try container.decodeIfPresent(PromptSnapshot.self, forKey: .compressedSnapshot)
    }
}

struct ContextPromptBuildResult {
    let messages: [Message]
    let summaryBlocksUsed: Int
}

struct ContextPromptBuilder {
    static func build(
        chat: Chat,
        pendingUserMessage: Message?,
        mode: ChatRequestMode,
        keepLastN: Int
    ) -> ContextPromptBuildResult {
        let history = chat.messages + (pendingUserMessage.map { [$0] } ?? [])

        let baseSystemMessages = makeSystemMessages(chat: chat)

        switch mode {
        case .fullHistory:
            return ContextPromptBuildResult(
                messages: baseSystemMessages + history,
                summaryBlocksUsed: 0
            )
        case .compressed:
            let safeKeepLastN = max(0, keepLastN)
            let tailStart = max(0, history.count - safeKeepLastN)
            let tail = Array(history.suffix(history.count - tailStart))
            let sortedSummaries = chat.summaryBlocks.sorted { lhs, rhs in
                if lhs.fromMessageIndex == rhs.fromMessageIndex {
                    return lhs.toMessageIndex < rhs.toMessageIndex
                }
                return lhs.fromMessageIndex < rhs.fromMessageIndex
            }

            var messages = baseSystemMessages
            if !sortedSummaries.isEmpty {
                let summaryText = sortedSummaries.map { block in
                    "[\(block.fromMessageIndex)-\(block.toMessageIndex)]\n\(block.summaryText)"
                }.joined(separator: "\n\n")
                messages.append(Message(role: .system, content: "SUMMARY SO FAR:\n\n\(summaryText)"))
            }
            messages.append(contentsOf: tail)

            return ContextPromptBuildResult(
                messages: messages,
                summaryBlocksUsed: sortedSummaries.count
            )
        }
    }

    private static func makeSystemMessages(chat: Chat) -> [Message] {
        let trimmedInstructions = chat.systemInstructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInstructions.isEmpty else { return [] }
        return [Message(role: .system, content: trimmedInstructions)]
    }
}

actor ContextCompressor {
    private var activeChatIDs: Set<UUID> = []

    func compressIfNeeded(
        chat: Chat,
        keepLastN: Int,
        summarizeChunkSize: Int,
        summaryModel: String,
        summaryMaxTokens: Int,
        client: any LLMClient,
        apiKey: String
    ) async -> [SummaryBlock] {
        guard keepLastN >= 0, summarizeChunkSize > 0 else {
            return []
        }

        guard !apiKey.isEmpty else {
            return []
        }

        if activeChatIDs.contains(chat.id) {
            return []
        }

        activeChatIDs.insert(chat.id)
        defer { activeChatIDs.remove(chat.id) }

        var workingChat = chat
        var blocks: [SummaryBlock] = []

        while let range = Self.nextChunkRange(chat: workingChat, keepLastN: keepLastN, chunkSize: summarizeChunkSize) {
            do {
                let summary = try await summarizeRange(
                    chat: workingChat,
                    range: range,
                    summaryModel: summaryModel,
                    summaryMaxTokens: summaryMaxTokens,
                    client: client,
                    apiKey: apiKey
                )
                blocks.append(summary)
                workingChat.summaryBlocks.append(summary)
            } catch {
                print("⚠️ ContextCompressor failed for chat=\(chat.id.uuidString): \(error)")
                break
            }
        }

        return blocks
    }

    static func nextChunkRange(chat: Chat, keepLastN: Int, chunkSize: Int) -> ClosedRange<Int>? {
        guard chunkSize > 0 else { return nil }
        let totalMessages = chat.messages.count
        let tailStartIndex = max(0, totalMessages - max(0, keepLastN))

        let summarizedUpTo = chat.summaryBlocks.map(\.toMessageIndex).max() ?? -1
        let pendingStart = summarizedUpTo + 1
        let pendingEnd = tailStartIndex - 1

        guard pendingStart <= pendingEnd else { return nil }
        let pendingCount = pendingEnd - pendingStart + 1
        guard pendingCount >= chunkSize else { return nil }

        return pendingStart...(pendingStart + chunkSize - 1)
    }

    private func summarizeRange(
        chat: Chat,
        range: ClosedRange<Int>,
        summaryModel: String,
        summaryMaxTokens: Int,
        client: any LLMClient,
        apiKey: String
    ) async throws -> SummaryBlock {
        let excerptMessages = Array(chat.messages[range])
        let excerptText = excerptMessages.enumerated().map { index, message in
            "\(range.lowerBound + index). [\(message.role.rawValue)] \(message.content)"
        }.joined(separator: "\n\n")

        let summarySystem = "You are a conversation compressor. Summarize the provided chat excerpt. Keep: facts, user preferences, constraints, decisions, plans, important names/terms, pending questions. Do NOT invent. Be concise."
        let summaryUser = "Summarize this excerpt. Return STRICT format:\n\nFacts:\n- ...\nDecisions:\n- ...\nOpen questions:\n- ...\nGlossary:\n- ...\nDo NOT forget:\n- ...\n\nMax \(summaryMaxTokens) tokens.\n\nExcerpt:\n\n\(excerptText)"

        let requestMessages = [
            Message(role: .system, content: summarySystem),
            Message(role: .user, content: summaryUser)
        ]

        let start = DispatchTime.now().uptimeNanoseconds
        let response = try await client.sendConversation(
            messages: requestMessages,
            apiKey: apiKey,
            model: summaryModel,
            options: Options(
                format: .plainText,
                maxOutputTokens: summaryMaxTokens,
                stopMarker: nil,
                instructions: nil,
                temperature: 0.2
            )
        )
        let end = DispatchTime.now().uptimeNanoseconds

        return SummaryBlock(
            chatId: chat.id,
            fromMessageIndex: range.lowerBound,
            toMessageIndex: range.upperBound,
            summaryText: response.text,
            inputTokens: response.usage.inputTokens,
            outputTokens: response.usage.outputTokens,
            totalTokens: response.usage.inputTokens + response.usage.outputTokens,
            latencyMs: Int((end - start) / 1_000_000)
        )
    }
}
