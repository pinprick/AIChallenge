import Foundation

struct TurnMetrics: Codable {
    var userMessageTokens: Int
    var historyTokens: Int
    var systemTokens: Int?
    var plannedInputTokens: Int
    var requestInputTokens: Int
    var responseOutputTokens: Int
    var totalTokens: Int
    var costInput: Double?
    var costOutput: Double?
    var costTotal: Double?
    var modelName: String
    var tokenCountMode: String
    var isLocalEstimate: Bool
    var timestamp: Date
    var latencyMs: Int
    var overflowPlanned: Bool
    var overflowError: Bool
    var errorDescription: String?
}

struct TurnRecord: Codable, Identifiable {
    let id: UUID
    let userText: String
    let requestInputDump: String
    let responseText: String?
    let rawError: String?
    let metrics: TurnMetrics

    init(
        id: UUID = UUID(),
        userText: String,
        requestInputDump: String,
        responseText: String?,
        rawError: String?,
        metrics: TurnMetrics
    ) {
        self.id = id
        self.userText = userText
        self.requestInputDump = requestInputDump
        self.responseText = responseText
        self.rawError = rawError
        self.metrics = metrics
    }
}
