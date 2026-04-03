import Foundation

struct FileAssistantCommand: Equatable {
    let originalText: String
    let goal: String
    let commandPrefix: String

    static func parse(_ text: String) -> FileAssistantCommand? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["/files", "/project"]

        for prefix in prefixes where trimmed.hasPrefix(prefix) {
            let suffix = String(trimmed.dropFirst(prefix.count))
            if let first = suffix.first, !first.isWhitespace {
                return nil
            }

            let goal = suffix.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !goal.isEmpty else { return nil }

            return FileAssistantCommand(
                originalText: trimmed,
                goal: goal,
                commandPrefix: prefix
            )
        }

        return nil
    }
}

struct FileAssistantCommandResponse {
    let text: String
    let result: FileAssistantResult?
    let trace: AgentRunTrace
    let artifacts: [TaskArtifact]
}

struct FileAssistantCommandHandler {
    private let mcpOrchestrator: any MCPOrchestrating

    init(mcpOrchestrator: any MCPOrchestrating) {
        self.mcpOrchestrator = mcpOrchestrator
    }

    func handle(
        command: FileAssistantCommand,
        client: any LLMClient,
        apiKey: String?,
        generationModel: String
    ) async -> FileAssistantCommandResponse {
        let request = classify(goal: command.goal, commandPrefix: command.commandPrefix)
        var trace = AgentRunTrace(userText: command.originalText)
        var records: [FileToolCallRecord] = []

        do {
            switch request.taskType {
            case .findUsages:
                let outcome = try await runFindUsages(request: request, trace: &trace, records: &records)
                return finalizeResponse(
                    text: outcome.text,
                    result: outcome.result,
                    trace: &trace,
                    artifacts: outcome.artifacts
                )
            case .updateDocs:
                let outcome = try await runUpdateDocs(
                    request: request,
                    client: client,
                    apiKey: apiKey,
                    generationModel: generationModel,
                    trace: &trace,
                    records: &records
                )
                return finalizeResponse(
                    text: outcome.text,
                    result: outcome.result,
                    trace: &trace,
                    artifacts: outcome.artifacts
                )
            default:
                let text = """
                Команда `\(command.commandPrefix)` уже распознала file-задачу, но в этом билде end-to-end реализованы сценарии:
                - `find usages`
                - `update docs from code`
                """
                return finalizeResponse(text: text, result: nil, trace: &trace, artifacts: [])
            }
        } catch {
            trace.status = .failure
            trace.totalDurationMs = 0
            trace.steps.append(
                AgentExecutionTraceStep(
                    stepIndex: trace.steps.count + 1,
                    actionType: .error,
                    resultSummary: error.localizedDescription.condensedSummary(limit: 180),
                    durationMs: 0,
                    status: .failure,
                    detail: error.localizedDescription
                )
            )
            return FileAssistantCommandResponse(
                text: """
                Не удалось выполнить file-assistant задачу.

                Причина: \(error.localizedDescription)
                """,
                result: nil,
                trace: trace,
                artifacts: []
            )
        }
    }

    private func runFindUsages(
        request: FileTaskRequest,
        trace: inout AgentRunTrace,
        records: inout [FileToolCallRecord]
    ) async throws -> (text: String, result: FileAssistantResult, artifacts: [TaskArtifact]) {
        guard let target = request.target, !target.isEmpty else {
            throw OpenAIClientError.apiError("Не удалось определить, что именно искать в проекте.")
        }

        let tools = await mcpOrchestrator.availableTools()
        guard let searchTool = resolveTool(from: tools, candidates: ["search_in_files"]),
              let readTool = resolveTool(from: tools, candidates: ["read_file"]) else {
            throw OpenAIClientError.apiError("File MCP tools are unavailable. Check MCP settings and server connection.")
        }

        let searchExecution = try await executeTool(
            searchTool,
            arguments: [
                "query": .string(target),
                "extensions": .array([.string(".swift"), .string(".md"), .string(".yml"), .string(".yaml")]),
                "max_results": .number(40)
            ],
            trace: &trace,
            records: &records
        )
        let searchPayload = try searchExecution.result.decodedPayload(FileSearchPayload.self)
        let results = searchPayload.matches.map(\.searchResult)
        let uniquePaths = Array(NSOrderedSet(array: results.map(\.path))) as? [String] ?? []

        var analyzedFiles: [String] = []
        for path in uniquePaths.prefix(3) {
            let readExecution = try await executeTool(
                readTool,
                arguments: [
                    "path": .string(path),
                    "max_chars": .number(6_000)
                ],
                trace: &trace,
                records: &records
            )
            let readPayload = try readExecution.result.decodedPayload(FileReadPayload.self)
            analyzedFiles.append(readPayload.path)
        }

        let groupedKinds = Dictionary(grouping: results, by: { ($0.matchKind?.isEmpty == false ? $0.matchKind! : "reference") })
        let groupedFindings = groupedKinds.keys.sorted().map { kind in
            "\(kind): \(groupedKinds[kind]?.count ?? 0)"
        }
        let highlights = Dictionary(grouping: results, by: \.path)
            .map { path, matches in "\(path): \(matches.count) matches" }
            .sorted()

        let summary: String
        if results.isEmpty {
            summary = "Совпадения для `\(target)` в project files не найдены."
        } else {
            summary = "Найдено \(results.count) совпадений для `\(target)` в \(uniquePaths.count) файлах."
        }

        let renderedMatches = results.prefix(8).map {
            "- `\($0.path):\($0.line)` [\($0.matchKind ?? "reference")] \($0.snippet)"
        }

        let analysis = FileAnalysisResult(
            summary: summary,
            files: uniquePaths,
            highlights: highlights,
            groupedFindings: groupedFindings
        )
        let result = FileAssistantResult(
            request: request,
            summary: summary,
            analyzedFiles: analyzedFiles.isEmpty ? uniquePaths : analyzedFiles,
            toolCalls: records,
            searchResults: results,
            analysis: analysis
        )

        let text = buildFindUsagesText(target: target, result: result, renderedMatches: renderedMatches)
        let artifacts = [
            TaskArtifact(
                id: "files-summary-\(UUID().uuidString)",
                type: .summary,
                title: "File Assistant Summary",
                stage: .execution,
                content: summary,
                items: groupedFindings + Array(highlights.prefix(5)),
                language: "markdown"
            ),
            TaskArtifact(
                id: "files-usage-\(UUID().uuidString)",
                type: .text,
                title: "Usage Matches",
                stage: .execution,
                content: renderedMatches.joined(separator: "\n"),
                items: uniquePaths,
                language: "markdown"
            )
        ]

        return (text, result, artifacts)
    }

    private func runUpdateDocs(
        request: FileTaskRequest,
        client: any LLMClient,
        apiKey: String?,
        generationModel: String,
        trace: inout AgentRunTrace,
        records: inout [FileToolCallRecord]
    ) async throws -> (text: String, result: FileAssistantResult, artifacts: [TaskArtifact]) {
        let tools = await mcpOrchestrator.availableTools()
        guard let listTool = resolveTool(from: tools, candidates: ["list_files"]),
              let readTool = resolveTool(from: tools, candidates: ["read_file"]),
              let diffTool = resolveTool(from: tools, candidates: ["generate_diff"]),
              let writeTool = resolveTool(from: tools, candidates: ["write_file"]) else {
            throw OpenAIClientError.apiError("Required file MCP tools were not found in the unified registry.")
        }

        let markdownListExecution = try await executeTool(
            listTool,
            arguments: [
                "path": .string("."),
                "recursive": .bool(true),
                "extensions": .array([.string(".md"), .string(".markdown")]),
                "limit": .number(300)
            ],
            trace: &trace,
            records: &records
        )
        let sourceListExecution = try await executeTool(
            listTool,
            arguments: [
                "path": .string("."),
                "recursive": .bool(true),
                "extensions": .array([.string(".swift")]),
                "exclude_patterns": .array([.string("*Tests*"), .string("*UITests*")]),
                "limit": .number(500)
            ],
            trace: &trace,
            records: &records
        )

        let markdownPayload = try markdownListExecution.result.decodedPayload(FileListPayload.self)
        let sourcePayload = try sourceListExecution.result.decodedPayload(FileListPayload.self)

        guard let documentationPath = selectDocumentationPath(
            from: markdownPayload.files,
            goal: request.goal,
            moduleHint: request.moduleHint
        ) else {
            throw OpenAIClientError.apiError("Не удалось найти README/docs файл для обновления.")
        }

        let sourcePaths = selectSourcePaths(
            from: sourcePayload.files,
            goal: request.goal,
            moduleHint: request.moduleHint,
            documentationPath: documentationPath
        )
        let effectiveSourcePaths = Array(sourcePaths.prefix(3))
        guard effectiveSourcePaths.count >= 2 else {
            throw OpenAIClientError.apiError("Для обновления документации нужно минимум 2 source files.")
        }

        let docReadExecution = try await executeTool(
            readTool,
            arguments: [
                "path": .string(documentationPath),
                "max_chars": .number(10_000)
            ],
            trace: &trace,
            records: &records
        )
        let currentDoc = try docReadExecution.result.decodedPayload(FileReadPayload.self)

        var sourceReads: [FileReadPayload] = []
        for path in effectiveSourcePaths {
            let execution = try await executeTool(
                readTool,
                arguments: [
                    "path": .string(path),
                    "max_chars": .number(8_000)
                ],
                trace: &trace,
                records: &records
            )
            sourceReads.append(try execution.result.decodedPayload(FileReadPayload.self))
        }

        let generation = try await generateDocumentation(
            request: request,
            currentDoc: currentDoc,
            sourceReads: sourceReads,
            client: client,
            apiKey: apiKey,
            model: generationModel
        )

        let diffExecution = try await executeTool(
            diffTool,
            arguments: [
                "path": .string(documentationPath),
                "new_content": .string(generation.updatedReadme),
                "max_lines": .number(160)
            ],
            trace: &trace,
            records: &records
        )
        let diffPayload = try diffExecution.result.decodedPayload(FileDiffPayload.self)

        let writeExecution = try await executeTool(
            writeTool,
            arguments: [
                "path": .string(documentationPath),
                "content": .string(generation.updatedReadme),
                "max_diff_lines": .number(160)
            ],
            trace: &trace,
            records: &records
        )
        let writePayload = try writeExecution.result.decodedPayload(FileWritePayload.self)

        let changeSummary = FileChangeSummary(
            path: documentationPath,
            changeType: writePayload.changeType,
            summary: generation.summary,
            changedSections: generation.changes,
            diffPreview: diffPayload.diff.nilIfEmpty
        )
        let editResult = FileEditResult(
            path: documentationPath,
            updatedContent: generation.updatedReadme,
            changeSummary: changeSummary,
            diff: diffPayload.diff.nilIfEmpty
        )
        let analyzedFiles = [documentationPath] + sourceReads.map(\.path)
        let analysis = FileAnalysisResult(
            summary: generation.summary,
            files: analyzedFiles,
            highlights: sourceReads.map { "\($0.path) (\($0.truncated ? "truncated" : "full"))" },
            groupedFindings: generation.changes
        )
        let result = FileAssistantResult(
            request: request,
            summary: generation.summary,
            analyzedFiles: analyzedFiles,
            toolCalls: records,
            searchResults: [],
            analysis: analysis,
            editResult: editResult
        )

        let text = buildUpdateDocsText(result: result)
        let artifacts = [
            TaskArtifact(
                id: "files-doc-summary-\(UUID().uuidString)",
                type: .summary,
                title: "Documentation Update",
                stage: .execution,
                content: generation.summary,
                items: analyzedFiles,
                language: "markdown"
            ),
            TaskArtifact(
                id: "files-doc-diff-\(UUID().uuidString)",
                type: .code,
                title: "README Diff",
                stage: .execution,
                content: diffPayload.diff.nilIfEmpty,
                items: generation.changes,
                language: "diff"
            )
        ]

        return (text, result, artifacts)
    }

    private func finalizeResponse(
        text: String,
        result: FileAssistantResult?,
        trace: inout AgentRunTrace,
        artifacts: [TaskArtifact]
    ) -> FileAssistantCommandResponse {
        trace.status = .success
        trace.finalAnswer = text
        trace.steps.append(
            AgentExecutionTraceStep(
                stepIndex: trace.steps.count + 1,
                actionType: .finalAnswer,
                resultSummary: text.condensedSummary(limit: 200),
                durationMs: 0,
                status: .success
            )
        )

        return FileAssistantCommandResponse(
            text: text,
            result: result,
            trace: trace,
            artifacts: artifacts
        )
    }

    private func classify(goal: String, commandPrefix: String) -> FileTaskRequest {
        let normalized = goal.lowercased()
        let target = extractTarget(from: goal)
        let moduleHint = extractModuleHint(from: goal)

        let type: FileTaskType
        if normalized.contains("readme") || normalized.contains("docs") || normalized.contains("documentation") ||
            normalized.contains("документац") || normalized.contains("обнови readme") || normalized.contains("sync docs") {
            type = .updateDocs
        } else if normalized.contains("usage") || normalized.contains("uses") || normalized.contains("used") ||
            normalized.contains("использ") || normalized.contains("найди все места") || normalized.contains("где в проекте") {
            type = .findUsages
        } else if normalized.contains("diff") || normalized.contains("changelog") {
            type = .prepareDiff
        } else if normalized.contains("validate") || normalized.contains("documented") || normalized.contains("проверь") {
            type = .validateFiles
        } else {
            type = .findUsages
        }

        return FileTaskRequest(
            goal: goal,
            taskType: type,
            target: target,
            moduleHint: moduleHint,
            commandPrefix: commandPrefix
        )
    }

    private func extractTarget(from goal: String) -> String? {
        let patterns = [
            #"(?i)find all usages of\s+(.+)$"#,
            #"(?i)where is\s+(.+?)\s+used$"#,
            #"(?i)найди все места,\s*где используется\s+(.+)$"#,
            #"(?i)где в проекте используется\s+(.+)$"#
        ]

        for pattern in patterns {
            if let match = goal.firstMatch(for: pattern, group: 1) {
                return match.cleanedIntentFragment()
            }
        }

        return nil
    }

    private func extractModuleHint(from goal: String) -> String? {
        let patterns = [
            #"(?i)readme(?:\s+of|\s+for)?\s+([a-zA-Z0-9_\-]+)"#,
            #"(?i)документац(?:ию|ии)?\s+([a-zA-Z0-9_\-]+)"#,
            #"(?i)модул[яе]\s+([a-zA-Z0-9_\-]+)"#,
            #"(?i)module\s+([a-zA-Z0-9_\-]+)"#
        ]

        for pattern in patterns {
            if let match = goal.firstMatch(for: pattern, group: 1) {
                return match.cleanedIntentFragment()
            }
        }

        return nil
    }

    private func selectDocumentationPath(from files: [String], goal: String, moduleHint: String?) -> String? {
        let tokens = scoringTokens(goal: goal, moduleHint: moduleHint)

        return files.max { lhs, rhs in
            scoreDocumentationPath(lhs, tokens: tokens) < scoreDocumentationPath(rhs, tokens: tokens)
        }
    }

    private func selectSourcePaths(
        from files: [String],
        goal: String,
        moduleHint: String?,
        documentationPath: String
    ) -> [String] {
        let tokens = scoringTokens(goal: goal, moduleHint: moduleHint)
        let documentationDirectory = (documentationPath as NSString).deletingLastPathComponent.lowercased()

        return files.sorted { lhs, rhs in
            scoreSourcePath(lhs, tokens: tokens, documentationDirectory: documentationDirectory) >
                scoreSourcePath(rhs, tokens: tokens, documentationDirectory: documentationDirectory)
        }
    }

    private func scoreDocumentationPath(_ path: String, tokens: [String]) -> Int {
        let lowercased = path.lowercased()
        var score = lowercased.contains("readme") ? 10 : 0
        if lowercased.hasSuffix(".md") || lowercased.hasSuffix(".markdown") {
            score += 2
        }
        for token in tokens where lowercased.contains(token) {
            score += 5
        }
        return score
    }

    private func scoreSourcePath(_ path: String, tokens: [String], documentationDirectory: String) -> Int {
        let lowercased = path.lowercased()
        var score = lowercased.hasSuffix(".swift") ? 2 : 0
        if !documentationDirectory.isEmpty && lowercased.contains(documentationDirectory) {
            score += 4
        }
        for token in tokens where lowercased.contains(token) {
            score += 5
        }
        return score
    }

    private func scoringTokens(goal: String, moduleHint: String?) -> [String] {
        let base = [moduleHint, goal]
            .compactMap { $0?.lowercased() }
            .flatMap { value in
                value.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            }
            .filter { $0.count >= 3 }

        let stopwords: Set<String> = [
            "readme", "update", "docs", "based", "current", "code", "sync",
            "обнови", "документацию", "документации", "модуля", "module", "from", "with"
        ]
        return Array(NSOrderedSet(array: base.filter { !stopwords.contains($0) })) as? [String] ?? []
    }

    private func generateDocumentation(
        request: FileTaskRequest,
        currentDoc: FileReadPayload,
        sourceReads: [FileReadPayload],
        client: any LLMClient,
        apiKey: String?,
        model: String
    ) async throws -> FileGeneratedDocumentation {
        let fallback = fallbackDocumentation(
            request: request,
            currentDoc: currentDoc,
            sourceReads: sourceReads
        )

        if client.capabilities.requiresAPIKey,
           (apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            return fallback
        }

        let options = Options(
            format: client.capabilities.supportsStructuredOutput
                ? .jsonSchema(name: "file_docs_response", schema: documentationResponseSchema(), strict: true)
                : .plainText,
            generation: LLMGenerationConfig(temperature: 0, maxTokens: 1800)
        )
        let systemMessage = Message(
            role: .system,
            content: """
            You are updating project documentation from source files.
            Use only the provided README and source code.
            Preserve correct facts, avoid inventing APIs, and keep the README concise and practical.
            Return strict JSON only when JSON schema is enabled.
            """
        )
        let userMessage = Message(
            role: .user,
            content: documentationPrompt(
                request: request,
                currentDoc: currentDoc,
                sourceReads: sourceReads
            )
        )
        let response = try await client.sendConversation(
            messages: [systemMessage, userMessage],
            apiKey: apiKey,
            model: model,
            options: options
        )

        if client.capabilities.supportsStructuredOutput {
            return try decodeGeneratedDocumentation(from: response.text)
        }

        let updated = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.isEmpty else {
            return fallback
        }
        return FileGeneratedDocumentation(
            summary: "README синхронизирован по текущему коду и обновлён через LLM.",
            updatedReadme: updated,
            changes: sourceReads.map { "Учтён файл \($0.path)" }
        )
    }

    private func decodeGeneratedDocumentation(from text: String) throws -> FileGeneratedDocumentation {
        let decoder = JSONDecoder()
        if let data = text.data(using: .utf8),
           let decoded = try? decoder.decode(FileGeneratedDocumentation.self, from: data) {
            return decoded
        }

        guard let json = LLMResponseParser.extractJSONObject(from: text),
              let data = json.data(using: .utf8) else {
            throw OpenAIClientError.decodingFailed
        }
        return try decoder.decode(FileGeneratedDocumentation.self, from: data)
    }

    private func fallbackDocumentation(
        request: FileTaskRequest,
        currentDoc: FileReadPayload,
        sourceReads: [FileReadPayload]
    ) -> FileGeneratedDocumentation {
        let title = firstMarkdownTitle(in: currentDoc.content) ?? request.moduleHint ?? "Project Module"
        let apiHighlights = sourceReads.flatMap { payload in
            extractPublicSymbols(from: payload.content).map { "- `\($0)` (\(payload.path))" }
        }
        let bulletList = apiHighlights.isEmpty
            ? sourceReads.map { "- `\($0.path)`" }
            : apiHighlights

        let updatedReadme = """
        # \(title)

        ## Overview

        This README was refreshed from the current implementation files.

        ## Source Coverage

        \(sourceReads.map { "- `\($0.path)`" }.joined(separator: "\n"))

        ## Public API Highlights

        \(bulletList.joined(separator: "\n"))

        ## Notes

        - Generated from current code via the file assistant fallback path.
        - Review the examples and prose style if you need a more polished README.
        """

        return FileGeneratedDocumentation(
            summary: "README синхронизирован по текущему коду через deterministic fallback.",
            updatedReadme: updatedReadme,
            changes: [
                "Обновлён overview по текущим source files",
                "Добавлен раздел Source Coverage",
                "Добавлен раздел Public API Highlights"
            ]
        )
    }

    private func extractPublicSymbols(from content: String) -> [String] {
        let pattern = #"(?m)^\s*public\s+(?:final\s+)?(?:class|struct|enum|protocol|func)\s+([A-Za-z0-9_]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let nsrange = NSRange(content.startIndex..<content.endIndex, in: content)
        return regex.matches(in: content, range: nsrange).compactMap { match in
            guard let range = Range(match.range(at: 1), in: content) else { return nil }
            return String(content[range])
        }
    }

    private func firstMarkdownTitle(in content: String) -> String? {
        content.split(separator: "\n").first(where: { $0.hasPrefix("# ") }).map {
            $0.replacingOccurrences(of: "# ", with: "")
        }
    }

    private func documentationPrompt(
        request: FileTaskRequest,
        currentDoc: FileReadPayload,
        sourceReads: [FileReadPayload]
    ) -> String {
        let sourceBlocks = sourceReads.map { payload in
            """
            File: \(payload.path)
            Truncated: \(payload.truncated)
            Content:
            \(payload.content)
            """
        }.joined(separator: "\n\n")

        return """
        User goal: \(request.goal)
        Documentation path: \(currentDoc.path)

        Current README:
        \(currentDoc.content)

        Source files:
        \(sourceBlocks)

        Return JSON:
        {
          "summary": "string",
          "updatedReadme": "string",
          "changes": ["string"]
        }
        """
    }

    private func documentationResponseSchema() -> JSONValue {
        .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "properties": .object([
                "summary": .object(["type": .string("string")]),
                "updatedReadme": .object(["type": .string("string")]),
                "changes": .object([
                    "type": .string("array"),
                    "items": .object(["type": .string("string")])
                ])
            ]),
            "required": .array([
                .string("summary"),
                .string("updatedReadme"),
                .string("changes")
            ])
        ])
    }

    private func buildFindUsagesText(target: String, result: FileAssistantResult, renderedMatches: [String]) -> String {
        var sections: [String] = [
            "# File Assistant",
            "",
            "## Scenario",
            "find usages for `\(target)`",
            "",
            "## Summary",
            result.summary
        ]

        if !result.analyzedFiles.isEmpty {
            sections.append("")
            sections.append("## Files")
            sections.append(contentsOf: result.analyzedFiles.map { "- `\($0)`" })
        }

        if !result.analysis.groupedFindings.isEmpty {
            sections.append("")
            sections.append("## Usage Groups")
            sections.append(contentsOf: result.analysis.groupedFindings.map { "- \($0)" })
        }

        if !renderedMatches.isEmpty {
            sections.append("")
            sections.append("## Matches")
            sections.append(contentsOf: renderedMatches)
        }

        return sections.joined(separator: "\n")
    }

    private func buildUpdateDocsText(result: FileAssistantResult) -> String {
        var sections: [String] = [
            "# File Assistant",
            "",
            "## Scenario",
            "update docs from code",
            "",
            "## Summary",
            result.summary
        ]

        sections.append("")
        sections.append("## Files Analyzed")
        sections.append(contentsOf: result.analyzedFiles.map { "- `\($0)`" })

        if let editResult = result.editResult {
            sections.append("")
            sections.append("## Updated File")
            sections.append("- `\(editResult.path)` (\(editResult.changeSummary.changeType))")

            if !editResult.changeSummary.changedSections.isEmpty {
                sections.append("")
                sections.append("## Changes")
                sections.append(contentsOf: editResult.changeSummary.changedSections.map { "- \($0)" })
            }

            if let diff = editResult.diff, !diff.isEmpty {
                sections.append("")
                sections.append("## Diff Preview")
                sections.append("```diff")
                sections.append(diff)
                sections.append("```")
            }
        }

        return sections.joined(separator: "\n")
    }

    private func resolveTool(from tools: [MCPToolDescriptor], candidates: [String]) -> MCPToolDescriptor? {
        for candidate in candidates {
            let normalizedCandidate = normalizeToolName(candidate)
            if let exact = tools.first(where: {
                normalizeToolName($0.name) == normalizedCandidate ||
                normalizeToolName($0.resolvedOriginalName) == normalizedCandidate
            }) {
                return exact
            }
            if let partial = tools.first(where: {
                normalizeToolName($0.name).contains(normalizedCandidate) ||
                normalizeToolName($0.resolvedOriginalName).contains(normalizedCandidate)
            }) {
                return partial
            }
        }
        return nil
    }

    private func normalizeToolName(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: "-", with: "_")
    }

    private func executeTool(
        _ tool: MCPToolDescriptor,
        arguments: [String: RawJSONValue],
        trace: inout AgentRunTrace,
        records: inout [FileToolCallRecord]
    ) async throws -> MCPToolExecutionResult {
        let execution = try await mcpOrchestrator.executeTool(
            namedPublicName: tool.name,
            arguments: arguments
        )

        trace.steps.append(
            AgentExecutionTraceStep(
                stepIndex: trace.steps.count + 1,
                actionType: .toolCall,
                toolName: tool.name,
                routedServerName: execution.serverName,
                argumentsSummary: arguments.condensedSummary(limit: 160),
                resultSummary: execution.result.summaryText,
                durationMs: execution.durationMs,
                status: .success
            )
        )
        records.append(
            FileToolCallRecord(
                name: tool.name,
                serverName: execution.serverName,
                argumentsSummary: arguments.condensedSummary(limit: 160),
                resultSummary: execution.result.summaryText
            )
        )
        return execution
    }
}

private struct FileListPayload: Decodable {
    let files: [String]
}

private struct FileReadPayload: Decodable {
    let path: String
    let content: String
    let truncated: Bool
}

private struct FileSearchPayload: Decodable {
    let matches: [FileSearchMatchPayload]
}

private struct FileSearchMatchPayload: Decodable {
    let path: String
    let line: Int
    let snippet: String
    let matchKind: String?

    var searchResult: FileSearchResult {
        FileSearchResult(path: path, line: line, snippet: snippet, matchKind: matchKind)
    }
}

private struct FileDiffPayload: Decodable {
    let diff: String
}

private struct FileWritePayload: Decodable {
    let path: String
    let changeType: String
}

private struct FileGeneratedDocumentation: Codable {
    let summary: String
    let updatedReadme: String
    let changes: [String]
}

private extension String {
    func firstMatch(for pattern: String, group: Int) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(startIndex..<endIndex, in: self)
        guard let match = regex.firstMatch(in: self, range: range),
              let capturedRange = Range(match.range(at: group), in: self) else {
            return nil
        }
        return String(self[capturedRange])
    }

    func cleanedIntentFragment() -> String {
        trimmingCharacters(in: CharacterSet(charactersIn: " \n\t`'\".,!?"))
    }

    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension Dictionary where Key == String, Value == RawJSONValue {
    func condensedSummary(limit: Int) -> String {
        RawJSONValue.object(self).condensedSummary(limit: limit)
    }
}
