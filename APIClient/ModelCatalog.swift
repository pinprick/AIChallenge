import Foundation

struct ModelPricing: Codable {
    let pricePer1MInputTokens: Double
    let pricePer1MOutputTokens: Double
}

struct ModelCatalog {
    static let contextLimitByModel: [String: Int] = [
        OpenAIModel.gpt52.rawValue: 128_000,
        OpenAIModel.gpt51.rawValue: 128_000,
        OpenAIModel.gpt5Mini.rawValue: 128_000,
        OpenAIModel.gpt5Nano.rawValue: 128_000,
        OpenAIModel.gpt41.rawValue: 128_000,
        OpenAIModel.gpt41Mini.rawValue: 128_000,
        OpenAIModel.gpt41Nano.rawValue: 128_000
    ]

    static let pricingByModel: [String: ModelPricing] = [
        OpenAIModel.gpt52.rawValue: ModelPricing(pricePer1MInputTokens: 1.75, pricePer1MOutputTokens: 14.0),
        OpenAIModel.gpt51.rawValue: ModelPricing(pricePer1MInputTokens: 1.25, pricePer1MOutputTokens: 10.0),
        OpenAIModel.gpt5Mini.rawValue: ModelPricing(pricePer1MInputTokens: 0.25, pricePer1MOutputTokens: 2.0),
        OpenAIModel.gpt5Nano.rawValue: ModelPricing(pricePer1MInputTokens: 0.05, pricePer1MOutputTokens: 0.40),
        OpenAIModel.gpt41Mini.rawValue: ModelPricing(pricePer1MInputTokens: 0.40, pricePer1MOutputTokens: 1.60)        
    ]

    static func contextLimit(for modelName: String) -> Int? {
        contextLimitByModel[modelName]
    }

    static func pricing(for modelName: String) -> ModelPricing? {
        pricingByModel[modelName]
    }

    static func cost(inputTokens: Int, outputTokens: Int, modelName: String) -> (input: Double, output: Double, total: Double)? {
        guard let pricing = pricing(for: modelName) else {
            return nil
        }

        let inputCost = (Double(inputTokens) / 1_000_000.0) * pricing.pricePer1MInputTokens
        let outputCost = (Double(outputTokens) / 1_000_000.0) * pricing.pricePer1MOutputTokens
        return (inputCost, outputCost, inputCost + outputCost)
    }
}
