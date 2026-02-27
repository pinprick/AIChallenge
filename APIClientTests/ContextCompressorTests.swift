import Foundation
import Testing
@testable import APIClient

struct ContextCompressorTests {
    private func makeChat(messageCount: Int) -> Chat {
        var chat = Chat()
        chat.messages = (0..<messageCount).map { idx in
            let role: Role = idx % 2 == 0 ? .user : .assistant
            return Message(role: role, content: "m\(idx)")
        }
        return chat
    }

    @Test func noSummaryWhenTotalLessThanKeepLastN() {
        let chat = makeChat(messageCount: 8)
        let range = ContextCompressor.nextChunkRange(chat: chat, keepLastN: 14, chunkSize: 10)
        #expect(range == nil)
    }

    @Test func createsChunkRangeWhenEnoughOldMessages() {
        let chat = makeChat(messageCount: 30)
        let range = ContextCompressor.nextChunkRange(chat: chat, keepLastN: 14, chunkSize: 10)
        #expect(range == 0...9)
    }

    @Test func tailProtectionKeepsLastNUnsummarized() {
        var chat = makeChat(messageCount: 30)
        chat.summaryBlocks = [
            SummaryBlock(chatId: chat.id, fromMessageIndex: 0, toMessageIndex: 9, summaryText: "s1")
        ]

        let next = ContextCompressor.nextChunkRange(chat: chat, keepLastN: 14, chunkSize: 10)
        #expect(next == nil)
    }

    @Test func compressedPromptContainsSummariesAndTailOnly() {
        var chat = makeChat(messageCount: 20)
        chat.summaryBlocks = [
            SummaryBlock(chatId: chat.id, fromMessageIndex: 0, toMessageIndex: 9, summaryText: "Facts:\n- old data")
        ]

        let build = ContextPromptBuilder.build(
            chat: chat,
            pendingUserMessage: nil,
            mode: .compressed,
            keepLastN: 5
        )

        let hasSummary = build.messages.contains(where: { $0.role == .system && $0.content.contains("SUMMARY SO FAR") })
        #expect(hasSummary)
        #expect(build.summaryBlocksUsed == 1)

        let rawMessageContents = build.messages.filter { $0.role != .system }.map(\.content)
        #expect(rawMessageContents.contains("m19"))
        #expect(rawMessageContents.contains("m15"))
        #expect(!rawMessageContents.contains("m3"))
    }
}
