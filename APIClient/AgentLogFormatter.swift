import Foundation

struct AgentLogEntry {
    let turnNumber: Int
    let metrics: TurnMetrics
    let systemInstructionTokens: Int?
}

struct AgentLogFormatter {
    static func shortLine(_ entry: AgentLogEntry) -> String {
        let metrics = entry.metrics
        let costText = currency(metrics.costTotal)
        let systemText = entry.systemInstructionTokens.map(String.init) ?? "unknown"
        return "🧠 Agent model=\(metrics.modelName) preflight_user_tokens=\(metrics.userMessageTokens) preflight_history_tokens=\(metrics.historyTokens) preflight_system_tokens=\(systemText) preflight_planned_input=\(metrics.plannedInputTokens) usage_input=\(metrics.requestInputTokens) usage_output=\(metrics.responseOutputTokens) cost_total_usd=\(costText)"
    }

    static func verboseBlock(_ entry: AgentLogEntry) -> String {
        let metrics = entry.metrics
        let totalTokens = metrics.requestInputTokens + metrics.responseOutputTokens

        return """
────────────────────────────────────────
🧠 LLM TURN #\(entry.turnNumber) | model: \(metrics.modelName)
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
