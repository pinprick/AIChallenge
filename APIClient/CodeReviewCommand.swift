import Foundation

struct CodeReviewCommand: Equatable {
    let originalText: String
    let focus: String?

    static func parse(_ text: String) -> CodeReviewCommand? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/review") else { return nil }

        let suffix = String(trimmed.dropFirst("/review".count))
        if let first = suffix.first, !first.isWhitespace {
            return nil
        }

        let focus = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
        return CodeReviewCommand(
            originalText: trimmed,
            focus: focus.isEmpty ? nil : focus
        )
    }
}

struct CodeReviewCommandResponse {
    let text: String
    let result: CodeReviewResult?
    let ragContext: String?
}

struct CodeReviewCommandHandler {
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
        command: CodeReviewCommand,
        client: any LLMClient,
        apiKey: String?,
        generationModel: String
    ) async -> CodeReviewCommandResponse {
        do {
            let gitContext = try await loadGitContext()
            guard gitContext.hasChanges else {
                return CodeReviewCommandResponse(
                    text: "Нет изменений для ревью в текущем git-репозитории.",
                    result: nil,
                    ragContext: nil
                )
            }

            let fileContexts = await loadChangedFileContexts(changedFiles: gitContext.changedFiles)
            let ragContext = await loadRAGContext(for: gitContext, focus: command.focus)

            let reviewResult = try await generateReview(
                command: command,
                gitContext: gitContext,
                fileContexts: fileContexts,
                ragContext: ragContext,
                client: client,
                apiKey: apiKey,
                model: generationModel
            )

            return CodeReviewCommandResponse(
                text: reviewResult.chatFormattedText,
                result: reviewResult,
                ragContext: ragContext.combined
            )
        } catch {
            return CodeReviewCommandResponse(
                text: """
                Не удалось выполнить `/review`.

                Причина: \(error.localizedDescription)
                """,
                result: nil,
                ragContext: nil
            )
        }
    }

    private func loadGitContext() async throws -> ReviewGitContext {
        let tools = await mcpOrchestrator.availableTools()
        guard !tools.isEmpty else {
            throw OpenAIClientError.apiError("MCP tools are unavailable. Check MCP settings and server connection.")
        }

        let branchTool = findTool(in: tools, matchingAny: ["current_git_branch"])
        let diffTool = findTool(in: tools, matchingAny: ["git_diff"], excluding: ["summary"])
        let changedFilesTool = findTool(in: tools, matchingAny: ["git_changed_files"])
        let summaryTool = findTool(in: tools, matchingAny: ["git_diff_summary"])

        guard let branchTool, diffTool != nil || summaryTool != nil else {
            throw OpenAIClientError.apiError("Required git MCP tools were not found in the unified registry.")
        }

        let branchExecution = try await mcpOrchestrator.executeTool(namedPublicName: branchTool.name, arguments: [:])
        let branchPayload = try branchExecution.result.decodedPayload(ReviewBranchPayload.self)
        let summaryPayload: ReviewDiffSummaryPayload?
        if let summaryTool {
            let execution = try? await mcpOrchestrator.executeTool(namedPublicName: summaryTool.name, arguments: [
                "max_lines": .number(80)
            ])
            summaryPayload = execution.flatMap { try? $0.result.decodedPayload(ReviewDiffSummaryPayload.self) }
        } else {
            summaryPayload = nil
        }

        let diffPayload: ReviewGitDiffPayload
        if let diffTool {
            let execution = try await mcpOrchestrator.executeTool(namedPublicName: diffTool.name, arguments: [
                "max_chars": .number(35_000)
            ])
            if let decoded = try? execution.result.decodedPayload(ReviewGitDiffPayload.self) {
                diffPayload = decoded
            } else {
                diffPayload = ReviewGitDiffPayload(
                    repoPath: summaryPayload?.repoPath,
                    branch: branchPayload.branch,
                    diff: execution.result.modelOutputText,
                    truncated: false,
                    changedFiles: summaryPayload?.status.compactMap(Self.pathFromStatusLine) ?? [],
                    untrackedFiles: [],
                    hasChanges: true
                )
            }
        } else {
            diffPayload = ReviewGitDiffPayload(
                repoPath: summaryPayload?.repoPath,
                branch: branchPayload.branch,
                diff: "",
                truncated: false,
                changedFiles: summaryPayload?.status.compactMap(Self.pathFromStatusLine) ?? [],
                untrackedFiles: [],
                hasChanges: summaryPayload?.hasChanges ?? false
            )
        }

        let changedFilesPayload: ReviewChangedFilesPayload?
        if let changedFilesTool {
            let execution = try? await mcpOrchestrator.executeTool(namedPublicName: changedFilesTool.name, arguments: [
                "limit": .number(200)
            ])
            changedFilesPayload = execution.flatMap { try? $0.result.decodedPayload(ReviewChangedFilesPayload.self) }
        } else {
            changedFilesPayload = nil
        }

        let changedFiles = resolvedChangedFiles(
            explicit: changedFilesPayload?.files ?? [],
            diffPayload: diffPayload,
            summaryPayload: summaryPayload
        )

        return ReviewGitContext(
            branch: branchPayload.branch,
            repoName: branchPayload.repoName,
            diff: diffPayload.diff,
            diffIsTruncated: diffPayload.truncated,
            changedFiles: changedFiles,
            diffSummary: summaryPayload
        )
    }

    private func loadChangedFileContexts(changedFiles: [ReviewChangedFile]) async -> [ReviewFileContext] {
        let tools = await mcpOrchestrator.availableTools()
        guard let readFileTool = findTool(in: tools, matchingAny: ["read_project_file"]) else {
            return []
        }

        var contexts: [ReviewFileContext] = []
        for file in changedFiles {
            guard shouldReadFile(named: file.path) else { continue }
            if contexts.count >= 8 { break }

            do {
                let execution = try await mcpOrchestrator.executeTool(namedPublicName: readFileTool.name, arguments: [
                    "path": .string(file.path),
                    "max_chars": .number(6_000)
                ])
                let payload = try execution.result.decodedPayload(ReviewReadFilePayload.self)
                contexts.append(
                    ReviewFileContext(
                        path: payload.path,
                        status: file.status,
                        content: payload.content,
                        truncated: payload.truncated
                    )
                )
            } catch {
                continue
            }
        }

        return contexts
    }

    private func loadRAGContext(for gitContext: ReviewGitContext, focus: String?) async -> ReviewRAGContext {
        let files = gitContext.changedFiles.map(\.path)
        let baseQuery = buildRetrievalSeed(files: files, diff: gitContext.diff, focus: focus)

        async let docsResponse = ragService.search(
            request: RAGSearchRequest(
                query: "documentation architecture README design decisions for: \(baseQuery)",
                topK: 4,
                strategy: AppSettings.ragDefaultStrategy(),
                useQueryRewrite: true,
                useRelevanceFilter: true,
                topKBeforeFilter: AppSettings.ragTopKBeforeFilter(),
                topKAfterFilter: AppSettings.ragTopKAfterFilter(),
                similarityThreshold: AppSettings.ragSimilarityThreshold()
            )
        )

        async let codeResponse = ragService.search(
            request: RAGSearchRequest(
                query: "implementation code related to these files and changes: \(baseQuery)",
                topK: 4,
                strategy: AppSettings.ragDefaultStrategy(),
                useQueryRewrite: true,
                useRelevanceFilter: true,
                topKBeforeFilter: AppSettings.ragTopKBeforeFilter(),
                topKAfterFilter: AppSettings.ragTopKAfterFilter(),
                similarityThreshold: AppSettings.ragSimilarityThreshold()
            )
        )

        do {
            let docs = try await docsResponse
            let code = try await codeResponse

            let docsResults = classifyRAGResults(docs.results, preferDocumentation: true)
            let codeResults = classifyRAGResults(code.results, preferDocumentation: false)

            return ReviewRAGContext(
                docs: RAGContextFormatter.format(results: docsResults, maxResults: 3),
                code: RAGContextFormatter.format(results: codeResults, maxResults: 3)
            )
        } catch {
            return ReviewRAGContext(docs: nil, code: nil)
        }
    }

    private func generateReview(
        command: CodeReviewCommand,
        gitContext: ReviewGitContext,
        fileContexts: [ReviewFileContext],
        ragContext: ReviewRAGContext,
        client: any LLMClient,
        apiKey: String?,
        model: String
    ) async throws -> CodeReviewResult {
        if client.capabilities.requiresAPIKey,
           (apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            throw OpenAIClientError.missingAPIKey
        }

        let prompt = buildPrompt(
            command: command,
            gitContext: gitContext,
            fileContexts: fileContexts,
            ragContext: ragContext
        )

        let options = Options(
            format: client.capabilities.supportsStructuredOutput
                ? .jsonSchema(name: "code_review_response", schema: reviewResponseSchema(), strict: true)
                : .plainText,
            generation: AppSettings.generationConfig()
        )

        let systemMessage = Message(
            role: .system,
            content: """
            You are reviewing code changes in a git repository.
            Use only the provided diff, changed files, file contents, and retrieved context.
            Do not invent issues without evidence.
            If confidence is low, omit the issue.
            Return strict JSON only with the requested schema and no extra prose.
            """
        )
        let userMessage = Message(role: .user, content: prompt)
        let response = try await client.sendConversation(
            messages: [systemMessage, userMessage],
            apiKey: apiKey,
            model: model,
            options: options
        )

        var result = try decodeReviewResult(from: response.text)
        result.branch = gitContext.branch
        result.changedFiles = gitContext.changedFiles.map(\.path)
        result.generatedAt = Date()
        return result
    }

    private func decodeReviewResult(from text: String) throws -> CodeReviewResult {
        let decoder = JSONDecoder()
        if let data = text.data(using: .utf8),
           let decoded = try? decoder.decode(CodeReviewResult.self, from: data) {
            return decoded
        }

        guard let json = LLMResponseParser.extractJSONObject(from: text),
              let data = json.data(using: .utf8) else {
            throw OpenAIClientError.decodingFailed
        }

        return try decoder.decode(CodeReviewResult.self, from: data)
    }

    private func buildPrompt(
        command: CodeReviewCommand,
        gitContext: ReviewGitContext,
        fileContexts: [ReviewFileContext],
        ragContext: ReviewRAGContext
    ) -> String {
        var sections: [String] = []

        sections.append("Current branch: \(gitContext.branch)")
        if let repoName = gitContext.repoName, !repoName.isEmpty {
            sections.append("Repository: \(repoName)")
        }
        if let focus = command.focus {
            sections.append("User focus: \(focus)")
        }

        sections.append("Changed files (\(gitContext.changedFiles.count)):")
        sections.append(gitContext.changedFiles.map { "- [\($0.status)] \($0.path)" }.joined(separator: "\n"))

        if let summary = gitContext.diffSummary?.renderedText, !summary.isEmpty {
            sections.append("Git summary:\n\(summary)")
        }

        if !gitContext.diff.isEmpty {
            let suffix = gitContext.diffIsTruncated ? "\n[diff truncated]" : ""
            sections.append("Git diff:\n\(gitContext.diff)\(suffix)")
        } else {
            sections.append("Git diff:\n<empty diff; rely on changed files and file contents, which can happen for untracked files>")
        }

        if !fileContexts.isEmpty {
            let rendered = fileContexts.map { context in
                let suffix = context.truncated ? "\n[content truncated]" : ""
                return """
                File: \(context.path)
                Status: \(context.status)
                Content:
                \(context.content)\(suffix)
                """
            }.joined(separator: "\n\n")
            sections.append("Changed file contents:\n\(rendered)")
        }

        if let docs = ragContext.docs {
            sections.append("Documentation context:\n\(docs)")
        }
        if let code = ragContext.code {
            sections.append("Related code context:\n\(code)")
        }

        sections.append(
            """
            Return JSON with this contract:
            {
              "summary": "string",
              "bugs": [{ "id": "string", "severity": "high|medium|low", "file": "string|null", "title": "string", "explanation": "string", "recommendation": "string" }],
              "architectureIssues": [{ "id": "string", "severity": "high|medium|low", "file": "string|null", "title": "string", "explanation": "string", "recommendation": "string" }],
              "recommendations": [{ "id": "string", "severity": "high|medium|low", "file": "string|null", "title": "string", "explanation": "string", "recommendation": "string" }]
            }
            """
        )

        return sections.joined(separator: "\n\n")
    }

    private func reviewResponseSchema() -> JSONValue {
        let findingSchema: JSONValue = .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "properties": .object([
                "id": .object(["type": .string("string")]),
                "severity": .object([
                    "type": .string("string"),
                    "enum": .array([.string("high"), .string("medium"), .string("low")])
                ]),
                "file": .object([
                    "type": .array([.string("string"), .string("null")])
                ]),
                "title": .object(["type": .string("string")]),
                "explanation": .object(["type": .string("string")]),
                "recommendation": .object(["type": .string("string")])
            ]),
            "required": .array([
                .string("id"),
                .string("severity"),
                .string("file"),
                .string("title"),
                .string("explanation"),
                .string("recommendation")
            ])
        ])

        return .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "properties": .object([
                "summary": .object(["type": .string("string")]),
                "bugs": .object(["type": .string("array"), "items": findingSchema]),
                "architectureIssues": .object(["type": .string("array"), "items": findingSchema]),
                "recommendations": .object(["type": .string("array"), "items": findingSchema])
            ]),
            "required": .array([
                .string("summary"),
                .string("bugs"),
                .string("architectureIssues"),
                .string("recommendations")
            ])
        ])
    }

    private func buildRetrievalSeed(files: [String], diff: String, focus: String?) -> String {
        let joinedFiles = files.prefix(8).joined(separator: ", ")
        let diffSnippet: String
        if diff.count > 1_500 {
            let index = diff.index(diff.startIndex, offsetBy: 1_500)
            diffSnippet = String(diff[..<index])
        } else {
            diffSnippet = diff
        }
        return [joinedFiles, focus, diffSnippet]
            .compactMap { value in
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed?.isEmpty == false ? trimmed : nil
            }
            .joined(separator: "\n")
    }

    private func classifyRAGResults(_ results: [RAGSearchResult], preferDocumentation: Bool) -> [RAGSearchResult] {
        let preferred = results.filter { result in
            let lowercased = result.source.lowercased()
            let isDoc = lowercased.contains("/docs/")
                || lowercased.hasPrefix("docs/")
                || lowercased.contains("readme")
                || lowercased.hasSuffix(".md")
            return preferDocumentation ? isDoc : !isDoc
        }

        let fallback = preferred.isEmpty ? results : preferred
        return Array(fallback.prefix(3))
    }

    private func resolvedChangedFiles(
        explicit: [ReviewChangedFile],
        diffPayload: ReviewGitDiffPayload,
        summaryPayload: ReviewDiffSummaryPayload?
    ) -> [ReviewChangedFile] {
        if !explicit.isEmpty {
            return explicit
        }

        var seen: Set<String> = []
        var result: [ReviewChangedFile] = []

        for path in diffPayload.changedFiles where seen.insert(path).inserted {
            let status = diffPayload.untrackedFiles.contains(path) ? "??" : "M"
            result.append(ReviewChangedFile(path: path, status: status))
        }

        for line in summaryPayload?.status ?? [] {
            guard let path = Self.pathFromStatusLine(line), seen.insert(path).inserted else { continue }
            result.append(ReviewChangedFile(path: path, status: Self.statusFromStatusLine(line)))
        }

        return result
    }

    private func shouldReadFile(named path: String) -> Bool {
        let lowercased = path.lowercased()

        let ignoredSuffixes = [
            ".png", ".jpg", ".jpeg", ".gif", ".pdf", ".faiss", ".db", ".xcuserstate"
        ]
        if ignoredSuffixes.contains(where: { lowercased.hasSuffix($0) }) {
            return false
        }

        let ignoredFragments = [
            ".xcassets/", "deriveddata/", "build/", ".build/"
        ]
        if ignoredFragments.contains(where: lowercased.contains) {
            return false
        }

        return true
    }

    private func findTool(
        in tools: [MCPToolDescriptor],
        matchingAny patterns: [String],
        excluding excludedPatterns: [String] = []
    ) -> MCPToolDescriptor? {
        tools.first { descriptor in
            let normalized = normalizedToolName(descriptor)
            let matchesPattern = patterns.contains { normalized.contains($0) }
            let excluded = excludedPatterns.contains { normalized.contains($0) }
            return matchesPattern && !excluded
        }
    }

    private func normalizedToolName(_ descriptor: MCPToolDescriptor) -> String {
        [descriptor.name, descriptor.resolvedOriginalName]
            .joined(separator: " ")
            .replacingOccurrences(of: "-", with: "_")
            .lowercased()
    }

    private static func pathFromStatusLine(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return nil }
        let path = String(trimmed.dropFirst(3))
        if let renamedIndex = path.range(of: " -> ") {
            return String(path[renamedIndex.upperBound...])
        }
        return path.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func statusFromStatusLine(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return "M" }
        return String(trimmed.prefix(2)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct ReviewBranchPayload: Decodable {
    let repoName: String?
    let branch: String
}

private struct ReviewChangedFilesPayload: Decodable {
    let repoPath: String?
    let branch: String?
    let count: Int?
    let files: [ReviewChangedFile]
    let paths: [String]?
    let truncated: Bool?
    let hasChanges: Bool?
}

private struct ReviewChangedFile: Decodable, Hashable {
    let path: String
    let status: String
}

private struct ReviewGitDiffPayload: Decodable {
    let repoPath: String?
    let branch: String?
    let diff: String
    let truncated: Bool
    let changedFiles: [String]
    let untrackedFiles: [String]
    let hasChanges: Bool
}

private struct ReviewDiffSummaryPayload: Decodable {
    let repoPath: String?
    let branch: String?
    let status: [String]
    let diffStat: [String]
    let hasChanges: Bool

    var renderedText: String {
        let sections = [
            status.isEmpty ? nil : "Status:\n" + status.joined(separator: "\n"),
            diffStat.isEmpty ? nil : "Diff stat:\n" + diffStat.joined(separator: "\n")
        ].compactMap { $0 }
        return sections.joined(separator: "\n\n")
    }
}

private struct ReviewReadFilePayload: Decodable {
    let path: String
    let size: Int
    let content: String
    let truncated: Bool
}

private struct ReviewFileContext {
    let path: String
    let status: String
    let content: String
    let truncated: Bool
}

private struct ReviewGitContext {
    let branch: String
    let repoName: String?
    let diff: String
    let diffIsTruncated: Bool
    let changedFiles: [ReviewChangedFile]
    let diffSummary: ReviewDiffSummaryPayload?

    var hasChanges: Bool {
        !changedFiles.isEmpty || !diff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private struct ReviewRAGContext {
    let docs: String?
    let code: String?

    var combined: String? {
        [docs, code]
            .compactMap { value in
                let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed?.isEmpty == false ? trimmed : nil
            }
            .joined(separator: "\n\n")
            .nilIfEmpty
    }
}

private extension String {
    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
