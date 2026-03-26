import Foundation

struct AgentLogEntry {
    let turnNumber: Int
    let metrics: TurnMetrics
    let systemInstructionTokens: Int?
    let generationBackend: String?
    let provider: String?
    let endpoint: String?
}

struct AgentLogFormatter {
    static func shortLine(_ entry: AgentLogEntry) -> String {
        let metrics = entry.metrics
        let costText = currency(metrics.costTotal)
        let systemText = entry.systemInstructionTokens.map(String.init) ?? "unknown"
        let backendText = entry.generationBackend ?? "unknown"
        let providerText = entry.provider ?? "unknown"
        let endpointText = entry.endpoint ?? "unknown"
        return "🧠 Agent backend=\(backendText) provider=\(providerText) model=\(metrics.modelName) endpoint=\(endpointText) preflight_user_tokens=\(metrics.userMessageTokens) preflight_history_tokens=\(metrics.historyTokens) preflight_system_tokens=\(systemText) preflight_planned_input=\(metrics.plannedInputTokens) usage_input=\(metrics.requestInputTokens) usage_output=\(metrics.responseOutputTokens) cost_total_usd=\(costText)"
    }

    static func verboseBlock(_ entry: AgentLogEntry) -> String {
        let metrics = entry.metrics
        let totalTokens = metrics.requestInputTokens + metrics.responseOutputTokens

        return """
────────────────────────────────────────
🧠 LLM TURN #\(entry.turnNumber) | model: \(metrics.modelName)
Backend:            \(entry.generationBackend ?? "unknown")
Provider:           \(entry.provider ?? "unknown")
Endpoint:           \(entry.endpoint ?? "unknown")
────────────────────────────────────────
User tokens:        \(metrics.userMessageTokens)
History tokens:     \(metrics.historyTokens)
System tokens:      \(entry.systemInstructionTokens.map(String.init) ?? "unknown")
----------------------------------------
Planned input:      \(metrics.plannedInputTokens)
API input:          \(metrics.requestInputTokens)
Output tokens:      \(metrics.responseOutputTokens)
Total tokens:       \(totalTokens)
Cost total:         \(currency(metrics.costTotal))
────────────────────────────────────────
"""
    }

    private static func currency(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "$%.8f", value)
    }
}
