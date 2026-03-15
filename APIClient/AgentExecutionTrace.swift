import Foundation

enum AgentTraceStepType: String, Codable {
    case toolCall
    case finalAnswer
    case error
}

enum AgentTraceStepStatus: String, Codable {
    case success
    case failure
}

struct AgentExecutionTraceStep: Codable, Identifiable {
    let id: UUID
    let stepIndex: Int
    let actionType: AgentTraceStepType
    let toolName: String?
    let routedServerName: String?
    let argumentsSummary: String?
    let resultSummary: String?
    let durationMs: Int
    let status: AgentTraceStepStatus
    let detail: String?

    init(
        id: UUID = UUID(),
        stepIndex: Int,
        actionType: AgentTraceStepType,
        toolName: String? = nil,
        routedServerName: String? = nil,
        argumentsSummary: String? = nil,
        resultSummary: String? = nil,
        durationMs: Int,
        status: AgentTraceStepStatus,
        detail: String? = nil
    ) {
        self.id = id
        self.stepIndex = stepIndex
        self.actionType = actionType
        self.toolName = toolName
        self.routedServerName = routedServerName
        self.argumentsSummary = argumentsSummary
        self.resultSummary = resultSummary
        self.durationMs = durationMs
        self.status = status
        self.detail = detail
    }
}

struct AgentRunTrace: Codable, Identifiable {
    let id: UUID
    let startedAt: Date
    let userText: String
    var steps: [AgentExecutionTraceStep]
    var finalAnswer: String?
    var status: AgentTraceStepStatus
    var totalDurationMs: Int

    init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        userText: String,
        steps: [AgentExecutionTraceStep] = [],
        finalAnswer: String? = nil,
        status: AgentTraceStepStatus = .success,
        totalDurationMs: Int = 0
    ) {
        self.id = id
        self.startedAt = startedAt
        self.userText = userText
        self.steps = steps
        self.finalAnswer = finalAnswer
        self.status = status
        self.totalDurationMs = totalDurationMs
    }
}

struct AgentToolLoopError: LocalizedError {
    let message: String
    let trace: AgentRunTrace

    var errorDescription: String? { message }
}
