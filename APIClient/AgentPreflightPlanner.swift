import Foundation

struct PreflightTokenPlan {
    let userMessageTokens: Int
    let historyTokens: Int
    let plannedInputTokens: Int
    let overflowPlanned: Bool
    let modelContextLimit: Int?
}

struct AgentPreflightPlanner {
    static func plan(
        counter: any TokenCounter,
        modelName: String,
        userInput: Any,
        historyInput: TokenCountRequestInput,
        fullInput: TokenCountRequestInput,
        modelContextLimit: Int?
    ) async throws -> PreflightTokenPlan {
        let userTokens = try await counter.countTokens(model: modelName, input: userInput)
        let historyTokens = try await counter.countTokens(model: modelName, input: historyInput)
        let plannedInputTokens = try await counter.countTokens(model: modelName, input: fullInput)

        let overflowPlanned = modelContextLimit.map { plannedInputTokens > $0 } ?? false

        return PreflightTokenPlan(
            userMessageTokens: userTokens,
            historyTokens: historyTokens,
            plannedInputTokens: plannedInputTokens,
            overflowPlanned: overflowPlanned,
            modelContextLimit: modelContextLimit
        )
    }

    static func shouldBlock(overflowPlanned: Bool, handling: OverflowHandling) -> Bool {
        guard overflowPlanned else { return false }
        switch handling {
        case .blockBeforeSend:
            return true
        case .allowSendToShowBreak:
            return false
        }
    }
}
