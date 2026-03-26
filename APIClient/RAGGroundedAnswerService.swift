import Foundation

struct RAGGroundedAnswerResult {
    let answer: String
    let sources: [RAGGroundedSource]
    let quotes: [RAGGroundedQuote]
    let isInsufficientContext: Bool
    let validationIssues: [String]
    let fallbackReason: String?
}

struct RAGGroundedAnswerService {
    static let insufficientContextAnswer = "I don't know based on the available context. Please clarify."
    static let invalidGroundingAnswer = "I could not produce a grounded answer from the available context. Please clarify."

    private let client: any LLMClient

    init(client: any LLMClient) {
        self.client = client
    }

    func synthesize(
        query: String,
        response: RAGSearchResponse,
        apiKey: String?
    ) async -> RAGGroundedAnswerResult {
        if response.isInsufficientContext || response.results.isEmpty {
            let reason: String
            if response.isInsufficientContext {
                let bestScoreText = response.bestScore.map { String(format: "%.4f", $0) } ?? "nil"
                reason = "backend_insufficient_context(best_score=\(bestScoreText))"
            } else {
                reason = "empty_retrieval_results"
            }
            return Self.insufficientContextResult(reason: reason)
        }

        if !response.groundingValidationIssues.isEmpty {
            return Self.invalidGroundingResult(
                issues: response.groundingValidationIssues,
                reason: "retrieval_evidence_invalid",
                sources: response.sources,
                quotes: response.quotes
            )
        }

        let payload: RAGGroundedAnswerPayload
        do {
            let responseText: String
            if client.capabilities.supportsStructuredOutput {
                responseText = try await client.sendMessage(
                    input: groundedPrompt(query: query, response: response),
                    apiKey: apiKey,
                    options: Options(
                        format: .jsonSchema(
                            name: "grounded_rag_answer",
                            schema: groundedSchema(),
                            strict: true
                        ),
                        maxOutputTokens: AppSettings.maxOutputTokens(),
                        instructions: groundedInstructions(),
                        temperature: 0
                    )
                )
            } else {
                responseText = try await client.sendMessage(
                    input: groundedPrompt(query: query, response: response),
                    apiKey: apiKey,
                    options: Options(
                        format: .plainText,
                        maxOutputTokens: AppSettings.maxOutputTokens(),
                        instructions: groundedInstructions() + "\nReturn only compact JSON: {\"answer\":\"...\"}",
                        temperature: 0
                    )
                )
            }

            let normalized = normalizeJSONString(responseText)
            let data = Data(normalized.utf8)
            let decoder = JSONDecoder()
            payload = try decoder.decode(RAGGroundedAnswerPayload.self, from: data)
        } catch {
            return Self.invalidGroundingResult(
                issues: ["LLM grounded synthesis failed: \(error.localizedDescription)"],
                reason: "llm_grounded_synthesis_failed",
                sources: response.sources,
                quotes: response.quotes
            )
        }

        let answer = payload.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if answer.isEmpty {
            return Self.invalidGroundingResult(
                issues: ["Missing grounded answer text"],
                reason: "grounded_answer_missing",
                sources: response.sources,
                quotes: response.quotes
            )
        }

        return RAGGroundedAnswerResult(
            answer: answer,
            sources: response.sources,
            quotes: response.quotes,
            isInsufficientContext: false,
            validationIssues: [],
            fallbackReason: nil
        )
    }

    private static func insufficientContextResult(reason: String) -> RAGGroundedAnswerResult {
        RAGGroundedAnswerResult(
            answer: insufficientContextAnswer,
            sources: [],
            quotes: [],
            isInsufficientContext: true,
            validationIssues: [],
            fallbackReason: reason
        )
    }

    private static func invalidGroundingResult(
        issues: [String],
        reason: String,
        sources: [RAGGroundedSource],
        quotes: [RAGGroundedQuote]
    ) -> RAGGroundedAnswerResult {
        RAGGroundedAnswerResult(
            answer: invalidGroundingAnswer,
            sources: sources,
            quotes: quotes,
            isInsufficientContext: false,
            validationIssues: issues,
            fallbackReason: reason
        )
    }

    private func groundedInstructions() -> String {
        """
        Answer strictly and only from the provided retrieved chunks.
        Do not use outside knowledge.
        Return valid JSON matching the schema exactly.
        """
    }

    private func groundedPrompt(query: String, response: RAGSearchResponse) -> String {
        let chunks = response.results.map { result in
            """
            Chunk ID: \(result.chunkID)
            Source: \(result.source)
            Section: \(result.section.isEmpty ? "—" : result.section)
            Score: \(String(format: "%.4f", result.score))
            Matched child chunk: \(result.matchedChunkID ?? result.chunkID)
            Expansion mode: \(result.expansionMode ?? "matched_chunk")
            Text:
            \(result.text)
            """
        }.joined(separator: "\n\n")

        let evidenceSources = response.sources.map { source in
            "- \(source.source) | \(source.section.isEmpty ? "—" : source.section) | \(source.chunkID)"
        }.joined(separator: "\n")

        let evidenceQuotes = response.quotes.map { quote in
            "- \(quote.chunkID): \"\(quote.text)\""
        }.joined(separator: "\n")

        return """
        User question:
        \(query)

        Retrieval evidence sources:
        \(evidenceSources)

        Retrieval evidence quotes:
        \(evidenceQuotes)

        Retrieved chunks:
        \(chunks)
        """
    }

    private func groundedSchema() -> JSONValue {
        .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "properties": .object([
                "answer": .object([
                    "type": .string("string")
                ])
            ]),
            "required": .array([
                .string("answer")
            ])
        ])
    }

    private func normalizeJSONString(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }

        let withoutFences = trimmed
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return withoutFences
    }
}
