import Foundation

struct SupportAssistantService {
    private let ragService: any RAGServicing
    private let mcpOrchestrator: any MCPOrchestrating
    private let client: any LLMClient
    private let toolConfiguration: SupportMCPToolConfiguration
    private let promptBuilder: SupportPromptBuilder

    init(
        ragService: any RAGServicing = RAGService(),
        mcpOrchestrator: any MCPOrchestrating = MCPOrchestrator.shared,
        client: any LLMClient = AppLLMClient(),
        toolConfiguration: SupportMCPToolConfiguration = .default,
        promptBuilder: SupportPromptBuilder = SupportPromptBuilder()
    ) {
        self.ragService = ragService
        self.mcpOrchestrator = mcpOrchestrator
        self.client = client
        self.toolConfiguration = toolConfiguration
        self.promptBuilder = promptBuilder
    }

    func answer(
        request: SupportRequest,
        conversation: [SupportChatMessage],
        apiKey: String?
    ) async throws -> SupportAssistantResult {
        try validate(request: request, apiKey: apiKey)

        let start = DispatchTime.now().uptimeNanoseconds
        var trace = AgentRunTrace(userText: request.trimmedQuestion)

        let supportContextResult = await loadSupportContext(
            userId: request.trimmedUserId,
            ticketId: request.trimmedTicketId
        )
        async let ragLookup = loadRAGContext(question: request.trimmedQuestion)

        let ragResult = await ragLookup

        trace.steps.append(contentsOf: supportContextResult.traceSteps)

        let warnings = supportContextResult.warnings + ragResult.warnings

        let context = SupportContext(
            user: supportContextResult.user,
            ticket: supportContextResult.ticket,
            ticketMatchesUser: supportContextResult.ticketMatchesUser,
            ragChunks: ragResult.response?.results ?? [],
            warnings: warnings,
            ragDebugSnapshot: ragResult.snapshot
        )

        let prompt = promptBuilder.build(
            request: request,
            context: context,
            conversation: conversation
        )

        do {
            let generation = AppSettings.generationConfig()
            let response = try await client.sendConversation(
                messages: [
                    Message(role: .user, content: prompt.userPrompt)
                ],
                apiKey: apiKey,
                model: AppSettings.activeLLMModel(),
                options: Options(
                    format: .plainText,
                    stopMarker: AppSettings.stopMarker(),
                    instructions: prompt.systemInstructions,
                    generation: generation
                )
            )

            let answer = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let durationMs = Self.durationMs(since: start)
            trace.finalAnswer = answer
            trace.status = .success
            trace.totalDurationMs = durationMs
            trace.steps.append(
                AgentExecutionTraceStep(
                    stepIndex: trace.steps.count + 1,
                    actionType: .finalAnswer,
                    resultSummary: answer.condensedSummary(limit: 180),
                    durationMs: durationMs,
                    status: .success,
                    detail: "LLM model: \(AppSettings.activeLLMModel())"
                )
            )

            return SupportAssistantResult(
                answerText: answer,
                supportContext: context,
                debugInfo: SupportAnswerDebugInfo(
                    request: request,
                    context: context,
                    prompt: prompt,
                    answer: answer,
                    llmModel: AppSettings.activeLLMModel(),
                    trace: trace
                )
            )
        } catch let error as OpenAIClientError {
            throw SupportAssistantError.llmFailure(error.userMessage)
        } catch {
            throw SupportAssistantError.llmFailure(error.localizedDescription)
        }
    }

    private func validate(request: SupportRequest, apiKey: String?) throws {
        guard !request.trimmedUserId.isEmpty else {
            throw SupportAssistantError.emptyUserId
        }
        guard !request.trimmedTicketId.isEmpty else {
            throw SupportAssistantError.emptyTicketId
        }
        guard !request.trimmedQuestion.isEmpty else {
            throw SupportAssistantError.emptyQuestion
        }
        if client.capabilities.requiresAPIKey,
           (apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
            throw SupportAssistantError.missingAPIKey
        }
    }

    private func loadSupportContext(userId: String, ticketId: String) async -> AggregatedSupportContextResult {
        let tools = await mcpOrchestrator.availableTools()
        if let contextTool = resolveTool(from: tools, candidates: toolConfiguration.supportContextCandidates) {
            let aggregated = await executeAggregatedSupportContextTool(
                tool: contextTool,
                userId: userId,
                ticketId: ticketId
            )
            if aggregated.user != nil || aggregated.ticket != nil || aggregated.warnings.isEmpty == false {
                return aggregated
            }
        }

        let fallback = await loadSupportContextFallback(
            userId: userId,
            ticketId: ticketId,
            tools: tools
        )
        return fallback
    }

    private func executeAggregatedSupportContextTool(
        tool: MCPToolDescriptor,
        userId: String,
        ticketId: String
    ) async -> AggregatedSupportContextResult {
        let start = DispatchTime.now().uptimeNanoseconds

        do {
            let execution = try await mcpOrchestrator.executeTool(
                namedPublicName: tool.name,
                arguments: [
                    "user_id": .string(userId),
                    "ticket_id": .string(ticketId)
                ]
            )
            let payload = parsePayload(from: execution.result)

            let userPayload = payload["user"]?.objectValue
            let ticketPayload = payload["ticket"]?.objectValue
            let warnings = payload["warnings"]?.decodeArray([String].self) ?? []
            let ticketMatchesUser = payload["consistency"]?.objectValue?["ticketMatchesUser"]?.boolCoercedValue

            return AggregatedSupportContextResult(
                user: userPayload.map { SupportUserContext(requestedUserId: userId, toolName: tool.name, payload: $0) },
                ticket: ticketPayload.map { SupportTicketContext(requestedTicketId: ticketId, toolName: tool.name, payload: $0) },
                ticketMatchesUser: ticketMatchesUser,
                warnings: warnings,
                traceSteps: [
                    AgentExecutionTraceStep(
                        stepIndex: 1,
                        actionType: .toolCall,
                        toolName: tool.name,
                        routedServerName: execution.serverName,
                        argumentsSummary: "user_id=\(userId), ticket_id=\(ticketId)",
                        resultSummary: execution.result.summaryText,
                        durationMs: execution.durationMs,
                        status: .success
                    )
                ]
            )
        } catch {
            return AggregatedSupportContextResult(
                user: nil,
                ticket: nil,
                ticketMatchesUser: nil,
                warnings: ["Support context lookup failed: \(error.localizedDescription)"],
                traceSteps: [
                    AgentExecutionTraceStep(
                        stepIndex: 1,
                        actionType: .toolCall,
                        toolName: tool.name,
                        argumentsSummary: "user_id=\(userId), ticket_id=\(ticketId)",
                        durationMs: Self.durationMs(since: start),
                        status: .failure,
                        detail: error.localizedDescription
                    )
                ]
            )
        }
    }

    private func loadSupportContextFallback(
        userId: String,
        ticketId: String,
        tools: [MCPToolDescriptor]
    ) async -> AggregatedSupportContextResult {
        async let userLookup = loadContext(
            requestedId: userId,
            argumentKey: "user_id",
            candidates: toolConfiguration.userLookupCandidates,
            fallbackCandidates: ["id"],
            kindLabel: "user"
        ) { toolName, payload in
            let object = payload["user"]?.objectValue ?? payload
            return SupportUserContext(requestedUserId: userId, toolName: toolName, payload: object)
        }

        async let ticketLookup = loadContext(
            requestedId: ticketId,
            argumentKey: "ticket_id",
            candidates: toolConfiguration.ticketLookupCandidates,
            fallbackCandidates: ["id"],
            kindLabel: "ticket"
        ) { toolName, payload in
            let object = payload["ticket"]?.objectValue ?? payload
            return SupportTicketContext(requestedTicketId: ticketId, toolName: toolName, payload: object)
        }

        let userResult = await userLookup
        let ticketResult = await ticketLookup

        var warnings: [String] = ["Aggregated support context tool is unavailable, fallback to separate MCP lookups was used."]
        if let warning = userResult.warning {
            warnings.append(warning)
        }
        if let warning = ticketResult.warning {
            warnings.append(warning)
        }

        let ticketMatchesUser: Bool?
        if let requestedTicketUserId = ticketResult.context?.payload["userId"]?.stringValue,
           let loadedUserID = userResult.context?.payload["id"]?.stringValue {
            ticketMatchesUser = requestedTicketUserId == loadedUserID
            if ticketMatchesUser == false {
                warnings.append("The loaded ticket belongs to a different user.")
            }
        } else {
            ticketMatchesUser = nil
        }

        return AggregatedSupportContextResult(
            user: userResult.context,
            ticket: ticketResult.context,
            ticketMatchesUser: ticketMatchesUser,
            warnings: warnings,
            traceSteps: [userResult.traceStep, ticketResult.traceStep].compactMap { $0 }.enumerated().map { index, step in
                AgentExecutionTraceStep(
                    stepIndex: index + 1,
                    actionType: step.actionType,
                    toolName: step.toolName,
                    routedServerName: step.routedServerName,
                    argumentsSummary: step.argumentsSummary,
                    resultSummary: step.resultSummary,
                    durationMs: step.durationMs,
                    status: step.status,
                    detail: step.detail
                )
            }
        )
    }

    private func loadRAGContext(question: String) async -> RAGLookupResult {
        do {
            let response = try await ragService.search(
                request: RAGSearchRequest(
                    query: question,
                    topK: max(3, AppSettings.ragDefaultTopK()),
                    strategy: AppSettings.ragDefaultStrategy(),
                    useQueryRewrite: true,
                    useRelevanceFilter: true,
                    topKBeforeFilter: AppSettings.ragTopKBeforeFilter(),
                    topKAfterFilter: AppSettings.ragTopKAfterFilter(),
                    similarityThreshold: AppSettings.ragSimilarityThreshold()
                )
            )

            let snapshot = ChatRAGDebugSnapshot(
                originalQuery: question,
                retrievalQuery: response.query ?? question,
                rewriteMode: .server,
                rewrittenQuery: response.rewrittenQuery,
                rewriteSource: response.rewrittenQuery == nil ? .none : .server,
                rewriteFailed: false,
                rewriteErrorDescription: nil,
                retrieval: response.retrieval,
                resultCount: response.results.count,
                results: response.results,
                answer: nil,
                sources: response.sources,
                quotes: response.quotes,
                isInsufficientContext: response.isInsufficientContext,
                groundingValidationIssues: response.groundingValidationIssues,
                generationBackend: .cloud,
                generationModel: AppSettings.activeLLMModel()
            )

            var warnings: [String] = []
            if response.results.isEmpty {
                warnings.append("No relevant FAQ or documentation chunks were found.")
            }
            if response.isInsufficientContext {
                warnings.append("RAG returned insufficient context for a confident answer.")
            }

            return RAGLookupResult(response: response, snapshot: snapshot, warnings: warnings)
        } catch {
            return RAGLookupResult(
                response: nil,
                snapshot: nil,
                warnings: ["RAG retrieval failed: \(error.localizedDescription)"]
            )
        }
    }

    private func resolveTool(
        from tools: [MCPToolDescriptor],
        candidates: [String]
    ) -> MCPToolDescriptor? {
        for candidate in candidates {
            let normalizedCandidate = normalizedToolName(candidate)
            if let exact = tools.first(where: { normalizedToolName($0.name) == normalizedCandidate || normalizedToolName($0.resolvedOriginalName) == normalizedCandidate }) {
                return exact
            }
            if let partial = tools.first(where: {
                normalizedToolName($0.name).contains(normalizedCandidate) ||
                normalizedToolName($0.resolvedOriginalName).contains(normalizedCandidate)
            }) {
                return partial
            }
        }
        return nil
    }

    private func normalizedToolName(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "_")
            .lowercased()
    }

    private func parsePayload(from result: MCPToolCallResult) -> [String: RawJSONValue] {
        if let object = result.structuredContent?.objectValue {
            return object
        }

        for text in result.content?.compactMap(\.text) ?? [] {
            guard let data = text.data(using: .utf8),
                  let jsonObject = try? JSONSerialization.jsonObject(with: data),
                  let rawValue = RawJSONValue.make(jsonObject),
                  let object = rawValue.objectValue else {
                continue
            }
            return object
        }

        return [
            "raw_text": .string(result.modelOutputText)
        ]
    }

    private static func durationMs(since start: UInt64) -> Int {
        let end = DispatchTime.now().uptimeNanoseconds
        return Int((end - start) / 1_000_000)
    }

    private func loadContext<Context>(
        requestedId: String,
        argumentKey: String,
        candidates: [String],
        fallbackCandidates: [String],
        kindLabel: String,
        makeContext: (String, [String: RawJSONValue]) -> Context
    ) async -> LookupResult<Context> {
        let start = DispatchTime.now().uptimeNanoseconds
        let tools = await mcpOrchestrator.availableTools()
        guard let resolvedTool = resolveTool(from: tools, candidates: candidates) else {
            let warning = "MCP \(kindLabel) lookup tool is unavailable."
            return LookupResult(
                context: nil,
                warning: warning,
                traceStep: AgentExecutionTraceStep(
                    stepIndex: 0,
                    actionType: .toolCall,
                    toolName: candidates.first,
                    argumentsSummary: "\(argumentKey)=\(requestedId)",
                    durationMs: Self.durationMs(since: start),
                    status: .failure,
                    detail: warning
                )
            )
        }

        var lastError: Error?
        for key in [argumentKey] + fallbackCandidates {
            do {
                let execution = try await mcpOrchestrator.executeTool(
                    namedPublicName: resolvedTool.name,
                    arguments: [key: .string(requestedId)]
                )
                let payload = parsePayload(from: execution.result)
                return LookupResult(
                    context: makeContext(resolvedTool.name, payload),
                    warning: nil,
                    traceStep: AgentExecutionTraceStep(
                        stepIndex: 0,
                        actionType: .toolCall,
                        toolName: resolvedTool.name,
                        routedServerName: execution.serverName,
                        argumentsSummary: "\(key)=\(requestedId)",
                        resultSummary: execution.result.summaryText,
                        durationMs: execution.durationMs,
                        status: .success
                    )
                )
            } catch {
                lastError = error
            }
        }

        let warning = "Failed to load \(kindLabel) context for \(requestedId): \(lastError?.localizedDescription ?? "unknown error")"
        return LookupResult(
            context: nil,
            warning: warning,
            traceStep: AgentExecutionTraceStep(
                stepIndex: 0,
                actionType: .toolCall,
                toolName: candidates.first,
                argumentsSummary: "\(argumentKey)=\(requestedId)",
                durationMs: Self.durationMs(since: start),
                status: .failure,
                detail: warning
            )
        )
    }
}

private struct LookupResult<Context> {
    let context: Context?
    let warning: String?
    let traceStep: AgentExecutionTraceStep?
}

private struct RAGLookupResult {
    let response: RAGSearchResponse?
    let snapshot: ChatRAGDebugSnapshot?
    let warnings: [String]
}

private struct AggregatedSupportContextResult {
    let user: SupportUserContext?
    let ticket: SupportTicketContext?
    let ticketMatchesUser: Bool?
    let warnings: [String]
    let traceSteps: [AgentExecutionTraceStep]
}

private extension RawJSONValue {
    static func make(_ value: Any) -> RawJSONValue? {
        switch value {
        case let string as String:
            return .string(string)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            return .number(number.doubleValue)
        case let array as [Any]:
            return .array(array.compactMap(Self.make))
        case let dictionary as [String: Any]:
            let object = dictionary.compactMapValues(Self.make)
            return .object(object)
        case _ as NSNull:
            return .null
        default:
            return nil
        }
    }
}
