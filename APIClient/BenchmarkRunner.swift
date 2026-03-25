import Foundation

struct BenchmarkRunner {
    private let client: any LLMClient

    private let models: [OpenAIModel] = [.gpt5Nano, .gpt5Mini, .gpt52]

    init(client: any LLMClient = AppLLMClient()) {
        self.client = client
    }

    func run(prompt: String) async -> [BenchmarkResult] {
        var results: [BenchmarkResult] = []

        for model in models {
            let start = DispatchTime.now().uptimeNanoseconds

            do {
                let response = try await client.send(
                    request: LLMRequest(
                        model: model.rawValue,
                        input: .text(prompt),
                        apiKey: KeychainManager().readKey(),
                        options: .init()
                    )
                )
                let end = DispatchTime.now().uptimeNanoseconds

                let latencyMs = Int((end - start) / 1_000_000)
                let inputTokens = response.usage.inputTokens
                let outputTokens = response.usage.outputTokens
                let totalTokens = inputTokens + outputTokens
                let seconds = Double(end - start) / 1_000_000_000.0
                let tokensPerSecond = seconds > 0 ? Double(outputTokens) / seconds : 0
                let costUSD = calculateCost(model: model, inputTokens: inputTokens, outputTokens: outputTokens) ?? 0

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

    private func calculateCost(model: OpenAIModel, inputTokens: Int, outputTokens: Int) -> Double? {
        ModelCatalog.cost(inputTokens: inputTokens, outputTokens: outputTokens, modelName: model.rawValue)?.total
    }

    private func benchmarkErrorMessage(_ error: Error) -> String {
        if let apiError = error as? OpenAIClientError {
            return apiError.userMessage
        }
        return "Something went wrong."
    }
}
