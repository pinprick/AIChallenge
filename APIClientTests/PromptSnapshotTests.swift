import Foundation
import Testing
@testable import APIClient

struct PromptSnapshotTests {
    @Test func compressedRenderedTextIncludesSummaryBlock() {
        var chat = Chat(systemInstructions: "system")
        chat.messages = [
            Message(role: .user, content: "old user"),
            Message(role: .assistant, content: "old assistant"),
            Message(role: .user, content: "recent user")
        ]
        chat.summaryBlocks = [
            SummaryBlock(chatId: chat.id, fromMessageIndex: 0, toMessageIndex: 1, summaryText: "Facts:\n- archived")
        ]

        let snapshot = PromptSnapshotBuilder.build(
            chat: chat,
            pendingUserMessage: nil,
            mode: .compressed,
            model: OpenAIModel.gpt41Mini.rawValue,
            instructions: nil,
            keepLastN: 1,
            chunkSize: 2,
            estimatedInputTokens: nil
        )

        #expect(snapshot.renderedText.contains("SUMMARY SO FAR"))
        #expect(snapshot.renderedText.contains("archived"))
        #expect(snapshot.renderedText.contains("recent user"))
    }

    @Test func fullRenderedTextIncludesOldMessages() {
        var chat = Chat(systemInstructions: "system")
        chat.messages = [
            Message(role: .user, content: "u1"),
            Message(role: .assistant, content: "a1"),
            Message(role: .user, content: "u2")
        ]

        let snapshot = PromptSnapshotBuilder.build(
            chat: chat,
            pendingUserMessage: nil,
            mode: .fullHistory,
            model: OpenAIModel.gpt41Mini.rawValue,
            instructions: "top instructions",
            keepLastN: 1,
            chunkSize: 2,
            estimatedInputTokens: nil
        )

        #expect(snapshot.renderedText.contains("u1"))
        #expect(snapshot.renderedText.contains("a1"))
        #expect(snapshot.renderedText.contains("top instructions"))
    }

    @Test func rawJSONContainsRolesInCorrectOrder() {
        var chat = Chat(systemInstructions: "sys")
        chat.messages = [
            Message(role: .user, content: "u1"),
            Message(role: .assistant, content: "a1")
        ]

        let snapshot = PromptSnapshotBuilder.build(
            chat: chat,
            pendingUserMessage: Message(role: .user, content: "u2"),
            mode: .fullHistory,
            model: OpenAIModel.gpt41Mini.rawValue,
            instructions: nil,
            keepLastN: 2,
            chunkSize: 2,
            estimatedInputTokens: 10
        )

        let sysIndex = snapshot.rawJSON.range(of: "\"role\" : \"system\"")
        let userIndex = snapshot.rawJSON.range(of: "\"role\" : \"user\"")
        let assistantIndex = snapshot.rawJSON.range(of: "\"role\" : \"assistant\"")

        #expect(sysIndex != nil)
        #expect(userIndex != nil)
        #expect(assistantIndex != nil)
        #expect(sysIndex!.lowerBound < userIndex!.lowerBound)
        #expect(userIndex!.lowerBound < assistantIndex!.lowerBound)
    }
}
