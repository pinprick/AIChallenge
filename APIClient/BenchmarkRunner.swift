import Foundation

struct BenchmarkRunner {
    private let client: OpenAIClient

    private struct Pricing {
        let inputUSDPerMillion: Double
        let outputUSDPerMillion: Double
    }

    private let models: [OpenAIModel] = [.gpt5Nano, .gpt5Mini, .gpt52]

    private let pricingByModel: [OpenAIModel: Pricing] = [
        .gpt52: Pricing(inputUSDPerMillion: 1.75, outputUSDPerMillion: 14.0),
        .gpt5Mini: Pricing(inputUSDPerMillion: 0.25, outputUSDPerMillion: 2.0),
        .gpt5Nano: Pricing(inputUSDPerMillion: 0.05, outputUSDPerMillion: 0.40)
    ]

    init(client: OpenAIClient = OpenAIClient()) {
        self.client = client
    }

    func run(prompt: String) async -> [BenchmarkResult] {
        var results: [BenchmarkResult] = []

        for model in models {
            let start = DispatchTime.now().uptimeNanoseconds

            do {
                let response = try await client.send(prompt: prompt, model: model.rawValue)
                let end = DispatchTime.now().uptimeNanoseconds

                let latencyMs = Int((end - start) / 1_000_000)
                let inputTokens = response.usage.inputTokens
                let outputTokens = response.usage.outputTokens
                let totalTokens = inputTokens + outputTokens
                let seconds = Double(end - start) / 1_000_000_000.0
                let tokensPerSecond = seconds > 0 ? Double(outputTokens) / seconds : 0
                let costUSD = calculateCost(model: model, inputTokens: inputTokens, outputTokens: outputTokens)

                print("📊 Benchmark model=\(model.rawValue) latency_ms=\(latencyMs) input=\(inputTokens) output=\(outputTokens) total=\(totalTokens) cost_usd=\(costUSD)")

                results.append(
                    BenchmarkResult(
                        model: model.rawValue,
                        latencyMs: latencyMs,
                        inputTokens: inputTokens,
                        outputTokens: outputTokens,
                        totalTokens: totalTokens,
                        costUSD: costUSD,
                        tokensPerSecond: tokensPerSecond,
                        text: response.text
                    )
                )
            } catch {
                let end = DispatchTime.now().uptimeNanoseconds
                let latencyMs = Int((end - start) / 1_000_000)

                print("📊 Benchmark model=\(model.rawValue) latency_ms=\(latencyMs) input=0 output=0 total=0 cost_usd=0 error=\(error)")

                results.append(
                    BenchmarkResult(
                        model: model.rawValue,
                        latencyMs: latencyMs,
                        inputTokens: 0,
                        outputTokens: 0,
                        totalTokens: 0,
                        costUSD: 0,
                        tokensPerSecond: 0,
                        text: "Error: \(benchmarkErrorMessage(error))"
                    )
                )
            }
        }

        return results
    }

    private func calculateCost(model: OpenAIModel, inputTokens: Int, outputTokens: Int) -> Double {
        guard let pricing = pricingByModel[model] else { return 0 }

        let inputCost = (Double(inputTokens) / 1_000_000.0) * pricing.inputUSDPerMillion
        let outputCost = (Double(outputTokens) / 1_000_000.0) * pricing.outputUSDPerMillion
        return inputCost + outputCost
    }

    private func benchmarkErrorMessage(_ error: Error) -> String {
        if let apiError = error as? OpenAIClientError {
            return apiError.userMessage
        }
        return "Something went wrong."
    }
}
