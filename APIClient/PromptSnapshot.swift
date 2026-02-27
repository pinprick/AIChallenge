import Foundation

struct PromptSnapshotMessage: Codable {
    let role: String
    let content: String
}

struct PromptSnapshotStats: Codable {
    let messagesCount: Int
    let summaryBlocksCount: Int
    let keepLastN: Int
    let chunkSize: Int
    let estimatedInputTokens: Int?
}

struct PromptSnapshot: Codable {
    let mode: ChatRequestMode
    let model: String
    let instructions: String?
    let messages: [PromptSnapshotMessage]
    let renderedText: String
    let rawJSON: String
    let createdAt: Date
    let stats: PromptSnapshotStats
}

extension PromptSnapshot {
    func withEstimatedInputTokens(_ value: Int?) -> PromptSnapshot {
        PromptSnapshot(
            mode: mode,
            model: model,
            instructions: instructions,
            messages: messages,
            renderedText: renderedText,
            rawJSON: rawJSON,
            createdAt: createdAt,
            stats: PromptSnapshotStats(
                messagesCount: stats.messagesCount,
                summaryBlocksCount: stats.summaryBlocksCount,
                keepLastN: stats.keepLastN,
                chunkSize: stats.chunkSize,
                estimatedInputTokens: value ?? stats.estimatedInputTokens
            )
        )
    }
}

struct PromptSnapshotBuilder {
    static func build(
        chat: Chat,
        pendingUserMessage: Message?,
        mode: ChatRequestMode,
        model: String,
        instructions: String?,
        keepLastN: Int,
        chunkSize: Int,
        estimatedInputTokens: Int?
    ) -> PromptSnapshot {
        let payload = ContextPromptBuilder.build(
            chat: chat,
            pendingUserMessage: pendingUserMessage,
            mode: mode,
            keepLastN: keepLastN
        )

        let snapshotMessages = payload.messages.map {
            PromptSnapshotMessage(role: $0.role.rawValue, content: $0.content)
        }

        let renderedText = render(messages: snapshotMessages, instructions: instructions)
        let rawJSON = makeRawJSON(model: model, messages: payload.messages, instructions: instructions)

        return PromptSnapshot(
            mode: mode,
            model: model,
            instructions: instructions,
            messages: snapshotMessages,
            renderedText: renderedText,
            rawJSON: rawJSON,
            createdAt: Date(),
            stats: PromptSnapshotStats(
                messagesCount: payload.messages.count,
                summaryBlocksCount: payload.summaryBlocksUsed,
                keepLastN: keepLastN,
                chunkSize: chunkSize,
                estimatedInputTokens: estimatedInputTokens
            )
        )
    }

    private static func render(messages: [PromptSnapshotMessage], instructions: String?) -> String {
        var parts: [String] = []
        if let instructions, !instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("[instructions]\n\(instructions)")
        }

        parts.append(contentsOf: messages.map { message in
            "[\(message.role)]\n\(message.content)"
        })

        return parts.joined(separator: "\n\n")
    }

    private static func makeRawJSON(model: String, messages: [Message], instructions: String?) -> String {
        struct RawRequest: Encodable {
            let model: String
            let instructions: String?
            let input: [OpenAIClient.APIInputMessage]
        }

        let raw = RawRequest(
            model: model,
            instructions: instructions,
            input: OpenAIClient.makeAPIInputMessages(from: messages)
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(raw), let text = String(data: data, encoding: .utf8) else {
            return "<failed to render raw JSON>"
        }
        return text
    }
}
