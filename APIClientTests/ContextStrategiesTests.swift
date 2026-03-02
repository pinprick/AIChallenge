import Foundation
import Testing
@testable import APIClient

struct ContextStrategiesTests {
    private func makeMessages(_ count: Int) -> [Message] {
        (0..<count).map { idx in
            Message(role: idx.isMultiple(of: 2) ? .user : .assistant, content: "m\(idx)")
        }
    }

    @Test func slidingWindowUsesOnlyLastNMessages() {
        var chat = Chat(systemInstructions: "sys")
        chat.messages = makeMessages(12)

        let strategy = SlidingWindowContextStrategy()
        let built = strategy.buildContext(conversation: chat, windowSize: 6)

        #expect(built.messages.count == 6)
        #expect(built.messages.first?.content == "m6")
        #expect(built.messages.last?.content == "m11")
        #expect(built.systemParts.contains("sys"))
    }

    @Test func factsStrategyAddsFactsSystemBlock() {
        var chat = Chat(systemInstructions: "sys")
        chat.messages = makeMessages(4)
        chat.factsMemory = FactsMemory(facts: ["goal": "ship MVP", "constraint": "offline"], updatedAt: Date())

        let strategy = FactsContextStrategy()
        let built = strategy.buildContext(conversation: chat, windowSize: 3)

        #expect(built.systemParts.count >= 2)
        #expect(built.systemParts.joined(separator: "\n").contains("FACTS MEMORY"))
        #expect(built.systemParts.joined(separator: "\n").contains("goal"))
        #expect(built.messages.count == 3)
    }

    @Test func branchingStrategyUsesCurrentBranchChainAndWindow() {
        var chat = Chat(systemInstructions: "sys")
        chat.messages = makeMessages(6)
        chat.ensureBranchStateInitialized()
        let checkpoint = chat.createCheckpoint()
        #expect(checkpoint != nil)

        let newBranch = chat.createBranchFromCheckpoint(checkpointId: checkpoint!, name: "B")
        #expect(newBranch != nil)
        let switched = chat.switchBranch(newBranch!)
        #expect(switched)

        chat.appendMessageUsingCurrentStrategy(Message(role: .user, content: "branch-u"), strategy: .branching)
        chat.appendMessageUsingCurrentStrategy(Message(role: .assistant, content: "branch-a"), strategy: .branching)

        let strategy = BranchingContextStrategy()
        let built = strategy.buildContext(conversation: chat, windowSize: 3)
        let joined = built.messages.map(\.content).joined(separator: "|")

        #expect(joined.contains("branch-u"))
        #expect(joined.contains("branch-a"))
        #expect(built.messages.count == 3)
        #expect(built.debug.branchId == newBranch)
    }
}

