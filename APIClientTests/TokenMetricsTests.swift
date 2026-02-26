import Foundation
import Testing
@testable import APIClient

private struct MockTokenCounter: TokenCounter {
    let values: [String: Int]

    func countTokens(model: String, input: Any) async throws -> Int {
        if input is String {
            return values["user"] ?? 0
        }
        if let payload = input as? TokenCountRequestInput {
            switch payload.input {
            case .text:
                return values["user"] ?? 0
            case .conversation(let messages):
                if messages.count <= 2 {
                    return values["history"] ?? 0
                }
                return values["full"] ?? 0
            }
        }
        return 0
    }
}

struct TokenMetricsTests {
    @Test func preflightAggregatesUserHistoryAndFullInput() async throws {
        let counter = MockTokenCounter(values: ["user": 11, "history": 90, "full": 101])

        let historyMessages = [
            Message(role: .system, content: "sys"),
            Message(role: .assistant, content: "answer")
        ]
        let fullMessages = historyMessages + [Message(role: .user, content: "new")]

        let plan = try await AgentPreflightPlanner.plan(
            counter: counter,
            modelName: OpenAIModel.gpt52.rawValue,
            userInput: "new",
            historyInput: TokenCountRequestInput(
                input: .conversation(OpenAIClient.makeAPIInputMessages(from: historyMessages)),
                instructions: "follow"
            ),
            fullInput: TokenCountRequestInput(
                input: .conversation(OpenAIClient.makeAPIInputMessages(from: fullMessages)),
                instructions: "follow"
            ),
            modelContextLimit: 120
        )

        #expect(plan.userMessageTokens == 11)
        #expect(plan.historyTokens == 90)
        #expect(plan.plannedInputTokens == 101)
        #expect(plan.overflowPlanned == false)
    }

    @Test func overflowLogicSupportsBothModes() {
        #expect(AgentPreflightPlanner.shouldBlock(overflowPlanned: true, handling: .blockBeforeSend) == true)
        #expect(AgentPreflightPlanner.shouldBlock(overflowPlanned: true, handling: .allowSendToShowBreak) == false)
        #expect(AgentPreflightPlanner.shouldBlock(overflowPlanned: false, handling: .blockBeforeSend) == false)
    }

    @Test func costCalculationWorksAndHandlesMissingModel() {
        let known = ModelCatalog.cost(
            inputTokens: 10_000,
            outputTokens: 2_000,
            modelName: OpenAIModel.gpt52.rawValue
        )
        #expect(known != nil)
        #expect(known?.total ?? 0 > 0)

        let unknown = ModelCatalog.cost(inputTokens: 10_000, outputTokens: 2_000, modelName: "unknown-model")
        #expect(unknown == nil)
    }
}
