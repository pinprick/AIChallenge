import Foundation

struct LLMGenerationConfig: Codable, Equatable {
    var temperature: Double?
    var maxTokens: Int?
    var topK: Int?
    var topP: Double?
    var repeatPenalty: Double?
    var contextWindow: Int?

    init(
        temperature: Double? = nil,
        maxTokens: Int? = nil,
        topK: Int? = nil,
        topP: Double? = nil,
        repeatPenalty: Double? = nil,
        contextWindow: Int? = nil
    ) {
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.topK = topK
        self.topP = topP
        self.repeatPenalty = repeatPenalty
        self.contextWindow = contextWindow
    }

    var isEmpty: Bool {
        temperature == nil &&
        maxTokens == nil &&
        topK == nil &&
        topP == nil &&
        repeatPenalty == nil &&
        contextWindow == nil
    }

    func summaryPairs() -> [(String, String)] {
        var pairs: [(String, String)] = []
        if let temperature {
            pairs.append(("temperature", String(format: "%.2f", temperature)))
        }
        if let maxTokens {
            pairs.append(("maxTokens", String(maxTokens)))
        }
        if let topK {
            pairs.append(("topK", String(topK)))
        }
        if let topP {
            pairs.append(("topP", String(format: "%.2f", topP)))
        }
        if let repeatPenalty {
            pairs.append(("repeatPenalty", String(format: "%.2f", repeatPenalty)))
        }
        if let contextWindow {
            pairs.append(("contextWindow", String(contextWindow)))
        }
        return pairs
    }
}
