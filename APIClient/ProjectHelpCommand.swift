import Foundation

struct ProjectHelpCommand: Equatable {
    let originalText: String
    let query: String?

    var hasQuestion: Bool {
        guard let query else { return false }
        return !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func parse(_ text: String) -> ProjectHelpCommand? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/help") else { return nil }

        let suffix = String(trimmed.dropFirst("/help".count))
        if let first = suffix.first,
           !first.isWhitespace {
            return nil
        }

        let query = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        return ProjectHelpCommand(
            originalText: trimmed,
            query: query.isEmpty ? nil : query
        )
    }
}

struct ProjectHelpResponse {
    let text: String
    let ragContext: String?
    let snapshot: ChatRAGDebugSnapshot?
}

struct ProjectHelpCommandHandler {
    private let ragService: any RAGServicing
    private let mcpOrchestrator: any MCPOrchestrating

    init(
        ragService: any RAGServicing,
        mcpOrchestrator: any MCPOrchestrating
    ) {
        self.ragService = ragService
        self.mcpOrchestrator = mcpOrchestrator
    }

    func handle(
        command: ProjectHelpCommand,
        client: any LLMClient,
        apiKey: String?,
        generationBackend: RAGGenerationBackend,
        generationModel: String
    ) async -> ProjectHelpResponse {
        let mcpContext = await loadMCPContext()
        let retrievalQuery = command.query ?? defaultOverviewQuery

        do {
            let response = try await ragService.search(
                request: RAGSearchRequest(
                    query: retrievalQuery,
                    topK: max(3, AppSettings.ragDefaultTopK()),
                    strategy: AppSettings.ragDefaultStrategy(),
                    useQueryRewrite: true,
                    useRelevanceFilter: true,
                    topKBeforeFilter: AppSettings.ragTopKBeforeFilter(),
                    topKAfterFilter: AppSettings.ragTopKAfterFilter(),
                    similarityThreshold: AppSettings.ragSimilarityThreshold()
                )
            )

            let grounded = await synthesizeAnswerIfPossible(
                for: command,
                retrievalQuery: retrievalQuery,
                response: response,
                client: client,
                apiKey: apiKey
            )
            let formattedContext = RAGContextFormatter.format(
                results: response.results,
                maxResults: max(3, AppSettings.ragDefaultTopK())
            )
            let snapshot = ChatRAGDebugSnapshot(
                originalQuery: command.originalText,
                retrievalQuery: retrievalQuery,
                rewriteMode: .server,
                rewrittenQuery: response.rewrittenQuery,
                rewriteSource: response.rewrittenQuery == nil ? .none : .server,
                rewriteFailed: false,
                rewriteErrorDescription: nil,
                retrieval: response.retrieval,
                resultCount: response.results.count,
                results: response.results,
                answer: grounded.answer,
                sources: grounded.sources,
                quotes: grounded.quotes,
                isInsufficientContext: grounded.isInsufficientContext,
                groundingValidationIssues: grounded.validationIssues,
                generationBackend: generationBackend,
                generationModel: generationModel
            )

            return ProjectHelpResponse(
                text: composeResponse(
                    command: command,
                    grounded: grounded,
                    response: response,
                    mcpContext: mcpContext
                ),
                ragContext: formattedContext,
                snapshot: snapshot
            )
        } catch {
            return ProjectHelpResponse(
                text: composeFallbackResponse(
                    command: command,
                    mcpContext: mcpContext,
                    errorDescription: error.localizedDescription
                ),
                ragContext: nil,
                snapshot: ChatRAGDebugSnapshot(
                    originalQuery: command.originalText,
                    retrievalQuery: retrievalQuery,
                    rewriteMode: .server,
                    rewrittenQuery: nil,
                    rewriteSource: .none,
                    rewriteFailed: true,
                    rewriteErrorDescription: error.localizedDescription,
                    retrieval: nil,
                    resultCount: 0,
                    results: [],
                    answer: nil,
                    sources: [],
                    quotes: [],
                    isInsufficientContext: true,
                    groundingValidationIssues: [error.localizedDescription],
                    generationBackend: generationBackend,
                    generationModel: generationModel
                )
            )
        }
    }

    private var defaultOverviewQuery: String {
        "как устроен этот проект, где находится iOS агент, как устроены RAG и MCP"
    }

    private func synthesizeAnswerIfPossible(
        for command: ProjectHelpCommand,
        retrievalQuery: String,
        response: RAGSearchResponse,
        client: any LLMClient,
        apiKey: String?
    ) async -> RAGGroundedAnswerResult {
        guard command.hasQuestion else {
            return await extractiveOverviewResult(from: response)
        }
        guard !client.capabilities.requiresAPIKey || !(apiKey?.isEmpty ?? true) else {
            return await extractiveOverviewResult(from: response)
        }
        return await RAGGroundedAnswerService(client: client).synthesize(
            query: retrievalQuery,
            response: response,
            apiKey: apiKey
        )
    }

    private func extractiveOverviewResult(from response: RAGSearchResponse) async -> RAGGroundedAnswerResult {
        let lines = response.results.prefix(3).map { result in
            let section = result.section.trimmingCharacters(in: .whitespacesAndNewlines)
            if section.isEmpty {
                return "- \(result.source)"
            }
            return "- \(result.source) (\(section))"
        }
        let answer: String
        if lines.isEmpty {
            answer = "В доступной документации не нашлось релевантных разделов."
        } else {
            answer = "По найденной документации можно начать с этих источников:\n" + lines.joined(separator: "\n")
        }
        return RAGGroundedAnswerResult(
            answer: answer,
            sources: response.sources,
            quotes: response.quotes,
            isInsufficientContext: response.isInsufficientContext || response.results.isEmpty,
            validationIssues: [],
            fallbackReason: "extractive_help_summary"
        )
    }

    private func composeResponse(
        command: ProjectHelpCommand,
        grounded: RAGGroundedAnswerResult,
        response: RAGSearchResponse,
        mcpContext: ProjectHelpMCPContext
    ) -> String {
        if !command.hasQuestion {
            return composeOverview(
                overviewText: grounded.answer,
                response: response,
                mcpContext: mcpContext
            )
        }

        var sections: [String] = []
        if grounded.isInsufficientContext || grounded.answer == RAGGroundedAnswerService.invalidGroundingAnswer {
            sections.append("В документации проекта не хватило данных, чтобы уверенно ответить на этот вопрос.")
        } else {
            sections.append(grounded.answer)
        }

        if let branchLine = mcpContext.branchLine {
            sections.append("Project context: \(branchLine)")
        }

        let sources = formatSources(from: response)
        if !sources.isEmpty {
            sections.append("Источники:\n" + sources.joined(separator: "\n"))
        }

        if grounded.isInsufficientContext && response.results.isEmpty {
            sections.append("Подсказка: попробуйте спросить `/help как устроен проект?` или `/help где лежит логика RAG?`")
        }

        return sections.joined(separator: "\n\n")
    }

    private func composeOverview(
        overviewText: String,
        response: RAGSearchResponse,
        mcpContext: ProjectHelpMCPContext
    ) -> String {
        var sections: [String] = [
            """
            `/help` отвечает на вопросы о проекте по документации и доступному project-context.

            Примеры:
            - `/help как устроен проект?`
            - `/help где лежит логика RAG?`
            - `/help как работает MCP?`
            """
        ]

        if let branchLine = mcpContext.branchLine {
            sections.append("Project context: \(branchLine)")
        }

        sections.append(overviewText)

        let sources = formatSources(from: response)
        if !sources.isEmpty {
            sections.append("Ключевые источники:\n" + sources.joined(separator: "\n"))
        }

        return sections.joined(separator: "\n\n")
    }

    private func composeFallbackResponse(
        command: ProjectHelpCommand,
        mcpContext: ProjectHelpMCPContext,
        errorDescription: String
    ) -> String {
        var parts: [String] = []
        if command.hasQuestion {
            parts.append("Не удалось получить ответ из документации проекта через RAG.")
        } else {
            parts.append("`/help` отвечает по документации проекта, но сейчас retrieval недоступен.")
        }
        if let branchLine = mcpContext.branchLine {
            parts.append("Project context: \(branchLine)")
        }
        parts.append("Причина: \(errorDescription)")
        return parts.joined(separator: "\n\n")
    }

    private func formatSources(from response: RAGSearchResponse) -> [String] {
        let sourceItems = response.sources.isEmpty
            ? response.results.map { RAGGroundedSource(source: $0.source, section: $0.section, chunkID: $0.chunkID) }
            : response.sources

        var seen: Set<String> = []
        var lines: [String] = []
        for source in sourceItems {
            let section = source.section.trimmingCharacters(in: .whitespacesAndNewlines)
            let line = section.isEmpty ? "- \(source.source)" : "- \(source.source) (\(section))"
            if seen.insert(line).inserted {
                lines.append(line)
            }
            if lines.count == 5 {
                break
            }
        }
        return lines
    }

    private func loadMCPContext() async -> ProjectHelpMCPContext {
        let tools = await mcpOrchestrator.availableTools()
        guard let branchTool = tools.first(where: { normalizedToolName($0).contains("current_git_branch") }) else {
            return ProjectHelpMCPContext(branchLine: nil)
        }

        do {
            let execution = try await mcpOrchestrator.executeTool(namedPublicName: branchTool.name, arguments: [:])
            let branch = execution.result.structuredContent?.objectValue?["branch"]?.stringValue
            let repoName = execution.result.structuredContent?.objectValue?["repoName"]?.stringValue
            if let branch {
                let prefix = repoName.map { "\($0): " } ?? ""
                return ProjectHelpMCPContext(branchLine: "\(prefix)\(branch)")
            }
            return ProjectHelpMCPContext(branchLine: execution.result.summaryText)
        } catch {
            return ProjectHelpMCPContext(branchLine: "MCP tool error: \(error.localizedDescription)")
        }
    }

    private func normalizedToolName(_ descriptor: MCPToolDescriptor) -> String {
        [descriptor.name, descriptor.resolvedOriginalName]
            .joined(separator: " ")
            .replacingOccurrences(of: "-", with: "_")
            .lowercased()
    }
}

private struct ProjectHelpMCPContext {
    let branchLine: String?
}
