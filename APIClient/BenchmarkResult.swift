import Foundation

struct BenchmarkResult: Identifiable {
    let id = UUID()
    let model: String
    let latencyMs: Int
    let inputTokens: Int
    let outputTokens: Int
    let totalTokens: Int
    let costUSD: Double
    let tokensPerSecond: Double
    let text: String
}
