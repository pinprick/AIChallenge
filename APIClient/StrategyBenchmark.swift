import Foundation

struct StrategyBenchmarkResult: Identifiable {
    let id: UUID
    let strategy: ContextStrategyKind
    let model: String
    let totalInputTokens: Int
    let totalOutputTokens: Int
    let totalTokens: Int
    let totalCostUSD: Double?
    let finalResponseStep10: String?
    let finalResponseStep12: String?
    let errors: [String]
    let createdAt: Date

    init(
        id: UUID = UUID(),
        strategy: ContextStrategyKind,
        model: String,
        totalInputTokens: Int,
        totalOutputTokens: Int,
        totalTokens: Int,
        totalCostUSD: Double?,
        finalResponseStep10: String?,
        finalResponseStep12: String?,
        errors: [String],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.strategy = strategy
        self.model = model
        self.totalInputTokens = totalInputTokens
        self.totalOutputTokens = totalOutputTokens
        self.totalTokens = totalTokens
        self.totalCostUSD = totalCostUSD
        self.finalResponseStep10 = finalResponseStep10
        self.finalResponseStep12 = finalResponseStep12
        self.errors = errors
        self.createdAt = createdAt
    }
}

