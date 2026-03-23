import Foundation

enum RAGContextFormatter {
    static func format(
        results: [RAGSearchResult],
        maxResults: Int,
        maxCharactersPerChunk: Int = 900,
        maxTotalCharacters: Int = 4_500
    ) -> String? {
        guard !results.isEmpty, maxResults > 0 else { return nil }

        var parts: [String] = []
        var totalCharacters = 0

        for (index, result) in results.prefix(maxResults).enumerated() {
            let text = truncated(result.text, limit: maxCharactersPerChunk)
            let part = """
            Result \(index + 1)
            Source: \(fallback(result.source))
            Title: \(fallback(result.title))
            Section: \(fallback(result.section))
            Strategy: \(result.strategy.rawValue)
            Relevance score: \(String(format: "%.4f", result.score))
            Node kind: \(fallback(result.nodeKind ?? ""))
            Root document: \(fallback(result.rootDocumentID ?? ""))
            Parent node: \(fallback(result.parentID ?? ""))
            Matched child chunk: \(fallback(result.matchedChunkID ?? result.chunkID))
            Expansion mode: \(fallback(result.expansionMode ?? ""))
            Content:
            \(text)
            """

            if totalCharacters + part.count > maxTotalCharacters {
                break
            }

            parts.append(part)
            totalCharacters += part.count
        }

        guard !parts.isEmpty else { return nil }
        return """
        [KNOWLEDGE BASE CONTEXT]

        \(parts.joined(separator: "\n\n"))
        """
    }

    private static func truncated(_ text: String, limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let index = trimmed.index(trimmed.startIndex, offsetBy: limit)
        return "\(trimmed[..<index])..."
    }

    private static func fallback(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "—" : trimmed
    }
}
