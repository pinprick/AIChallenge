import Foundation

struct ParsedLLMResponse {
    let rawJSON: String?
    let envelope: LLMResponseEnvelope?
    let controlJSON: String?
}

struct LLMResponseParser {
    static func parse(_ text: String) -> ParsedLLMResponse {
        guard let rawJSON = extractJSONObject(from: text) else {
            return ParsedLLMResponse(rawJSON: nil, envelope: nil, controlJSON: nil)
        }

        let decoder = JSONDecoder()
        let data = Data(rawJSON.utf8)
        guard let envelope = try? decoder.decode(LLMResponseEnvelope.self, from: data) else {
            return ParsedLLMResponse(rawJSON: rawJSON, envelope: nil, controlJSON: rawJSON)
        }

        let controlJSON = extractControlJSON(from: rawJSON)
        return ParsedLLMResponse(rawJSON: rawJSON, envelope: envelope, controlJSON: controlJSON ?? rawJSON)
    }

    private static func extractControlJSON(from rawJSON: String) -> String? {
        guard let data = rawJSON.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let control = object["control"] else {
            return nil
        }
        guard JSONSerialization.isValidJSONObject(control),
              let controlData = try? JSONSerialization.data(withJSONObject: control) else {
            return nil
        }
        return String(data: controlData, encoding: .utf8)
    }

    static func extractJSONObject(from text: String) -> String? {
        let cleaned = text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = cleaned.firstIndex(of: "{"),
              let last = cleaned.lastIndex(of: "}") else {
            return nil
        }
        return String(cleaned[first...last])
    }
}
