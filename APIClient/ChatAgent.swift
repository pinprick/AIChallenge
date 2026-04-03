import Foundation

struct AgentResponse {
    let fullText: String
    let usageTokens: LLMUsage
    let modelId: String
    let turn: TurnRecord
}

enum OverflowHandling {
    case blockBeforeSend
    case allowSendToShowBreak
}

final class ChatAgent {
    private struct GenerationRuntime {
        let backend: RAGGenerationBackend
        let providerKind: LLMProviderKind
        let client: any LLMClient
        let modelName: String
        let endpointDescription: String
        let serviceName: String
        let apiKey: String?
    }

    private struct RAGContextPayload {
        let context: String?
        let debugSnapshot: ChatRAGDebugSnapshot?
        let response: RAGSearchResponse?
        let retrievalLatencyMs: Int
    }

    private(set) var chat: Chat
    private var state = AgentState()
    private var lastGenerationRuntimeForLogging: GenerationRuntime?

    private let store: any ChatStoreProtocol
    private let client: any LLMClient
    private let apiKeyProvider: () -> String?
    private let projectStore: any ProjectStoreProtocol
    private let userMemoryStore: any UserMemoryStoreProtocol
    private let remoteTokenCounter: RemoteTokenCounter
    private let localTokenCounter: LocalTokenCounter
    private let contextCompressor: ContextCompressor
    private let profileDetector: any TaskProfileDetecting
    private let scheduleExecutor: any ScheduleActionExecuting
    private let mcpOrchestrator: any MCPOrchestrating
    private let ragService: any RAGServicing
    private let ragQueryRewriteService: RAGQueryRewriteService

    var id: UUID { chat.id }
    var title: String { chat.title }
    var createdAt: Date { chat.createdAt }
    var updatedAt: Date { chat.updatedAt }
    var systemInstructions: String { chat.systemInstructions }
    var messages: [Message] { chat.messages }
    var turns: [TurnRecord] { chat.turns }
    var summaryBlocks: [SummaryBlock] { chat.summaryBlocks }
    var benchmarkEntries: [BenchmarkEntry] { chat.benchmarkEntries }
    var factsMemory: FactsMemory? { chat.factsMemory }
    var taskContext: TaskContext? { chat.taskContext }
    var taskArtifacts: [TaskArtifact] { chat.taskArtifacts }
    var lastRawJSONResponse: String? { chat.lastRawJSONResponse }
    var lastCodeReviewResult: CodeReviewResult? { chat.lastCodeReviewResult }
    var lastFileAssistantResult: FileAssistantResult? { chat.lastFileAssistantResult }
    var lastScheduleResponse: ScheduleLLMResponse? { chat.lastScheduleResponse }
    var planArtifact: PlanArtifact? { chat.planArtifact }
    var executionArtifact: ExecutionArtifact? { chat.executionArtifact }
    var validationArtifact: ValidationArtifact? { chat.validationArtifact }
    var invariantViolations: [InvariantViolation] { chat.invariantViolations }
    var agentRunTraces: [AgentRunTrace] { chat.agentRunTraces }
    var currentBranchId: UUID? { chat.branchState?.currentBranchId }
    var branches: [BranchState] { chat.branchSummaries() }
    var isRAGEnabled: Bool { chat.isRAGEnabled }
    var ragSettings: ChatRAGSettings { chat.ragSettings }
    var lastRAGContext: String? { chat.lastRAGContext }
    var lastRAGDebugSnapshot: ChatRAGDebugSnapshot? { chat.lastRAGDebugSnapshot }
    var ragComparisonRuns: [RAGComparisonRun] { chat.ragComparisonRuns }
    var generationBackendTitle: String { activeGenerationBackend().shortTitle }
    var generationModelName: String { activeGenerationRuntime().modelName }

    init(
        chat: Chat,
        store: any ChatStoreProtocol,
        client: any LLMClient,
        projectStore: any ProjectStoreProtocol = LocalProjectStore.shared,
        userMemoryStore: any UserMemoryStoreProtocol = LocalUserMemoryStore.shared,
        apiKeyProvider: @escaping () -> String?,
        contextCompressor: ContextCompressor = ContextCompressor(),
        profileDetector: any TaskProfileDetecting = TaskProfileDetector(),
        scheduleExecutor: any ScheduleActionExecuting = ScheduleActionExecutor(),
        mcpOrchestrator: any MCPOrchestrating = MCPOrchestrator.shared,
        ragService: any RAGServicing = RAGService(),
        ragQueryRewriteService: RAGQueryRewriteService = RAGQueryRewriteService()
    ) {
        self.chat = chat
        self.store = store
        self.client = client
        self.projectStore = projectStore
        self.userMemoryStore = userMemoryStore
        self.apiKeyProvider = apiKeyProvider
        self.remoteTokenCounter = RemoteTokenCounter(client: client, apiKeyProvider: apiKeyProvider)
        self.localTokenCounter = LocalTokenCounter()
        self.contextCompressor = contextCompressor
        self.profileDetector = profileDetector
        self.scheduleExecutor = scheduleExecutor
        self.mcpOrchestrator = mcpOrchestrator
        self.ragService = ragService
        self.ragQueryRewriteService = ragQueryRewriteService
    }

    private func generationRuntime(for backend: RAGGenerationBackend) -> GenerationRuntime {
        let trimmedKey = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !chat.isRAGEnabled && backend == .cloud {
            let providerKind = AppSettings.llmProviderKind()
            return GenerationRuntime(
                backend: .cloud,
                providerKind: providerKind,
                client: client,
                modelName: AppSettings.activeLLMModel(),
                endpointDescription: providerKind == .localHTTP
                    ? AppSettings.customLLMBaseURLString()
                    : "https://api.openai.com/v1/responses",
                serviceName: providerKind == .localHTTP ? "LocalLLMClient(AppLLMClient)" : "OpenAIClient(AppLLMClient)",
                apiKey: trimmedKey
            )
        }

        let configuration = AppSettings.configuration(for: backend.providerKind, apiKey: trimmedKey)
        let resolvedClient = LLMClientFactory().makeClient(configuration: configuration)
        return GenerationRuntime(
            backend: backend,
            providerKind: configuration.providerKind,
            client: resolvedClient,
            modelName: configuration.model,
            endpointDescription: configuration.providerKind == .localHTTP
                ? (configuration.baseURL?.absoluteString ?? "<invalid local endpoint>")
                : "https://api.openai.com/v1/responses",
            serviceName: configuration.providerKind == .localHTTP ? "LocalLLMClient" : "OpenAIClient",
            apiKey: configuration.apiKey
        )
    }

    private func activeGenerationRuntime() -> GenerationRuntime {
        guard chat.isRAGEnabled else {
            return generationRuntime(for: .cloud)
        }
        return generationRuntime(for: chat.ragSettings.generationBackend)
    }

    private func activeGenerationBackend() -> RAGGenerationBackend {
        chat.isRAGEnabled ? chat.ragSettings.generationBackend : .cloud
    }

    func send(
        userText: String,
        overflowHandling: OverflowHandling? = nil,
        strategyOverride: ContextStrategyKind? = nil,
        windowSizeOverride: Int? = nil
    ) async throws -> AgentResponse {
        syncChatStateFromStore()
        let trimmed = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OpenAIClientError.requestFailed
        }
        let strategyKind = strategyOverride ?? AppSettings.contextStrategyKind()

        if let helpCommand = ProjectHelpCommand.parse(trimmed) {
            return try await handleProjectHelpCommand(
                helpCommand,
                userText: trimmed,
                strategyKind: strategyKind
            )
        }

        if let reviewCommand = CodeReviewCommand.parse(trimmed) {
            return try await handleCodeReviewCommand(
                reviewCommand,
                userText: trimmed,
                strategyKind: strategyKind
            )
        }

        if let fileCommand = FileAssistantCommand.parse(trimmed) {
            return try await handleFileAssistantCommand(
                fileCommand,
                userText: trimmed,
                strategyKind: strategyKind
            )
        }

        let generationRuntime = activeGenerationRuntime()
        lastGenerationRuntimeForLogging = generationRuntime
        try validateGenerationRuntime(generationRuntime)
        let executionClient = generationRuntime.client
        let modelName = generationRuntime.modelName
        let effectiveOverflowHandling = overflowHandling ?? appOverflowHandlingSetting()
        let windowSize = max(6, min(30, windowSizeOverride ?? AppSettings.contextWindowSize()))
        let strategy = ContextStrategyFactory.make(kind: strategyKind)
        logGenerationRoute(
            scope: "chat_send",
            runtime: generationRuntime,
            extra: "rag_enabled=\(chat.isRAGEnabled) selected_backend=\(chat.ragSettings.generationBackend.rawValue)"
        )

        let mode = tokenCountModeFromSettings()
        let supportsMatchedRemoteCounter = generationRuntime.backend.providerKind == AppSettings.llmProviderKind()
        let counter: any TokenCounter = mode == .remotePreflight &&
            executionClient.capabilities.supportsRemoteTokenCounting &&
            supportsMatchedRemoteCounter
            ? remoteTokenCounter
            : localTokenCounter
        let verboseEnabled = AppSettings.verboseLogging()
        let invariantEnforcementMode = AppSettings.invariantEnforcementMode()

        ensureTaskContext()
        if chat.taskContext?.isPaused == true {
            throw OpenAIClientError.apiError("Task is paused. Resume to continue.")
        }
        await updateProfileForCurrentInput(trimmed)
        let effectiveProfile = chat.taskContext?.effectiveProfile
        let conversationMode = chat.taskContext?.conversationMode ?? .simpleChat
        let options = buildOptionsFromSettings(for: effectiveProfile)

        let userMessage = Message(chatId: chat.id, role: .user, content: trimmed)
        let historyBuilt = strategy.buildContext(conversation: chat, windowSize: windowSize)

        var workingChat = chat
        workingChat.appendMessageUsingCurrentStrategy(userMessage, strategy: strategyKind)
        let apiKey = generationRuntime.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        if executionClient.capabilities.requiresAPIKey,
           (apiKey?.isEmpty ?? true) {
            throw OpenAIClientError.missingAPIKey
        }

        let ragPayload = await retrieveKnowledgeBaseContext(
            for: trimmed,
            generationRuntime: generationRuntime
        )
        let knowledgeBaseContext = ragPayload.context
        workingChat.lastRAGContext = ragPayload.context
        workingChat.lastRAGDebugSnapshot = ragPayload.debugSnapshot

        await strategy.onUserMessage(
            message: userMessage,
            conversation: &workingChat,
            client: executionClient,
            apiKey: apiKey,
            options: options
        )
        let resolvedInvariants = loadResolvedInvariants(for: workingChat)
        let stagePrompt = stagePrompt(for: workingChat.taskContext)
        let profileInstruction = profileInstruction(for: workingChat.taskContext)

        let fullBuilt = strategy.buildContext(conversation: workingChat, windowSize: windowSize)
        let assembler = PromptAssembler(projectStore: projectStore, userMemoryStore: userMemoryStore)
        let fullBase = joinSystemBase(
            instructions: options.instructions,
            systemParts: fullBuilt.systemParts + [profileInstruction, stagePrompt].compactMap { $0 }
        )
        let assembledFull = assembler.assemble(
            chat: workingChat,
            sessionMessages: fullBuilt.messages,
            currentUserMessage: nil,
            baseInstructions: fullBase,
            knowledgeBaseContext: knowledgeBaseContext,
            taskContext: workingChat.taskContext,
            includeTaskState: conversationMode == .structuredTask,
            planArtifact: workingChat.planArtifact,
            executionArtifact: workingChat.executionArtifact,
            validationArtifact: workingChat.validationArtifact,
            invariants: resolvedInvariants,
            invariantEnforcementMode: invariantEnforcementMode
        )
        let requestMessagesForSend = assembledFull.messages

        let historyBase = joinSystemBase(
            instructions: options.instructions,
            systemParts: historyBuilt.systemParts + [profileInstruction, stagePrompt].compactMap { $0 }
        )
        let assembledHistory = assembler.assemble(
            chat: chat,
            sessionMessages: historyBuilt.messages,
            currentUserMessage: nil,
            baseInstructions: historyBase,
            taskContext: chat.taskContext,
            includeTaskState: conversationMode == .structuredTask,
            planArtifact: chat.planArtifact,
            executionArtifact: chat.executionArtifact,
            validationArtifact: chat.validationArtifact,
            invariants: resolvedInvariants,
            invariantEnforcementMode: invariantEnforcementMode
        )
        let historyMessagesForMetrics = assembledHistory.messages

        let contextLimit = ModelCatalog.contextLimit(for: modelName)
        let preflightCounter = counterForPlanner(counter: counter, mode: mode)
        let plan = try await AgentPreflightPlanner.plan(
            counter: preflightCounter,
            modelName: modelName,
            userInput: TokenCountRequestInput(
                input: .conversation([userMessage]),
                instructions: nil
            ),
            historyInput: TokenCountRequestInput(
                input: .conversation(historyMessagesForMetrics),
                instructions: nil
            ),
            fullInput: TokenCountRequestInput(
                input: .conversation(requestMessagesForSend),
                instructions: options.instructions
            ),
            modelContextLimit: contextLimit
        )

        let userMessageTokens = plan.userMessageTokens
        let historyTokens = plan.historyTokens
        let plannedInputTokens = plan.plannedInputTokens
        let overflowPlanned = plan.overflowPlanned
        let systemTokens = await preflightSystemTokens(
            using: preflightCounter,
            modelName: modelName,
            systemMessages: requestMessagesForSend.filter { $0.role == Role.system },
            instructions: options.instructions,
            userTokens: userMessageTokens,
            historyTokens: historyTokens,
            plannedInputTokens: plannedInputTokens
        )
        let requestInputDump = makeRequestInputDump(
            modelName: modelName,
            instructions: options.instructions,
            messages: requestMessagesForSend
        )

        let timestamp = Date()

        if verboseEnabled {
            let modes = resolvedMemoryModes(for: workingChat)
            verboseLog("🧠 Context strategy=\(strategyKind.rawValue) N=\(windowSize) wm_mode=\(modes.wm.title) lt_mode=\(modes.lt.title) branch_id=\(fullBuilt.debug.branchId?.uuidString ?? "-") checkpoints=\(fullBuilt.debug.checkpointCount) facts_count=\(fullBuilt.debug.factsCount) sent_messages=\(requestMessagesForSend.count)")
            verboseLog("🧠 selected_profile=\(effectiveProfile?.rawValue ?? "-") conversation_mode=\(conversationMode.rawValue) request_format=\(conversationMode.requestFormat)")
            verboseLog("🧠 Task stage=\(workingChat.taskContext?.stage.rawValue ?? "-") paused=\(workingChat.taskContext?.isPaused ?? false) invariants=\(resolvedInvariants.count)")
            verboseLog("🧠 invariant_enforcement_mode=\(invariantEnforcementMode.rawValue)")
            verboseLog("🧠 rag_enabled=\(workingChat.isRAGEnabled) rag_context_chars=\(knowledgeBaseContext?.count ?? 0)")
            verboseLog("🧠 Prompt sections tokens=\(assembledFull.sections.map { "\($0.id):\($0.tokenEstimate)" }.joined(separator: ", ")) total≈\(assembledFull.totalTokenEstimate)")
            verboseLog("🧠 prompt_before_send=\n\(requestInputDump)")
        }

        if AgentPreflightPlanner.shouldBlock(overflowPlanned: overflowPlanned, handling: effectiveOverflowHandling) {
            let description = "Planned input tokens \(plannedInputTokens) exceed model context limit \(contextLimit ?? -1)."
            let metrics = metricsForBlockedOverflow(
                userMessageTokens: userMessageTokens,
                historyTokens: historyTokens,
                systemTokens: systemTokens,
                plannedInputTokens: plannedInputTokens,
                modelName: modelName,
                mode: mode,
                timestamp: timestamp,
                description: description
            )

            let turn = TurnRecord(
                userText: trimmed,
                requestInputDump: requestInputDump,
                responseText: nil,
                rawError: description,
                metrics: metrics
            )
            chat.turns.append(turn)
            chat.updatedAt = Date()
            try store.save(chat: chat)
            printLog(for: turn)

            throw OpenAIClientError.apiError("Context limit exceeded before send: \(plannedInputTokens)/\(contextLimit ?? -1)")
        }

        chat = workingChat
        updateTitleIfNeeded(from: trimmed)
        chat.updatedAt = Date()
        try store.save(chat: chat)

        if chat.lastRAGDebugSnapshot?.isInsufficientContext == true {
            let assistantVisibleText = "Недостаточно данных. Уточните вопрос."
            let assistantMessage = Message(
                chatId: chat.id,
                role: .assistant,
                content: assistantVisibleText,
                inputTokens: 0,
                outputTokens: 0,
                totalTokens: 0,
                latencyMs: 0,
                grounding: MessageGrounding(snapshot: chat.lastRAGDebugSnapshot)
            )
            chat.appendMessageUsingCurrentStrategy(assistantMessage, strategy: strategyKind)
            chat.agentRunTraces.append(makePlainChatTrace(userText: trimmed, responseText: assistantVisibleText))

            let metrics = TurnMetrics(
                userMessageTokens: userMessageTokens,
                historyTokens: historyTokens,
                systemTokens: systemTokens,
                plannedInputTokens: plannedInputTokens,
                requestInputTokens: 0,
                responseOutputTokens: 0,
                totalTokens: 0,
                costInput: nil,
                costOutput: nil,
                costTotal: nil,
                modelName: modelName,
                tokenCountMode: mode.rawValue,
                isLocalEstimate: mode == .localEstimate,
                timestamp: timestamp,
                latencyMs: 0,
                overflowPlanned: overflowPlanned,
                overflowError: false,
                errorDescription: nil
            )
            let turn = TurnRecord(
                userText: trimmed,
                requestInputDump: requestInputDump,
                responseText: assistantVisibleText,
                rawError: nil,
                metrics: metrics
            )

            chat.turns.append(turn)
            chat.updatedAt = Date()
            try store.save(chat: chat)
            printLog(for: turn)

            return AgentResponse(
                fullText: assistantVisibleText,
                usageTokens: LLMUsage(inputTokens: 0, outputTokens: 0),
                modelId: modelName,
                turn: turn
            )
        }

        let start = DispatchTime.now().uptimeNanoseconds

        do {
            var executionOutcome: ToolLoopOutcome
            if !executionClient.capabilities.supportsToolCalling {
                let plainResponse = try await executionClient.sendConversation(
                    messages: requestMessagesForSend,
                    apiKey: apiKey,
                    model: modelName,
                    options: options
                )
                executionOutcome = ToolLoopOutcome(
                    response: plainResponse,
                    trace: makePlainChatTrace(userText: trimmed, responseText: plainResponse.text)
                )
            } else {
                executionOutcome = try await executeModelLoop(
                    client: executionClient,
                    messages: requestMessagesForSend,
                    apiKey: apiKey ?? "",
                    modelName: modelName,
                    options: options,
                    userText: trimmed
                )
            }
            var response = executionOutcome.response
            verboseLog("🧠 raw_llm_response=\n\(response.text)")
            let invariantsEngine = InvariantsEngine()
            var violations = invariantsEngine.violations(for: response.text, invariants: resolvedInvariants)
            verboseLog("🧠 invariant_violations=\(violations.isEmpty ? "none" : violations.map(\.description).joined(separator: " | "))")
            let usedMCPTools = executionOutcome.trace.steps.contains { $0.actionType == .toolCall }
            if !violations.isEmpty && !usedMCPTools {
                let retrySystemMessage = Message(
                    role: .system,
                    content: invariantsEngine.violationsInstruction(violations)
                )
                let retryMessages = requestMessagesForSend + [retrySystemMessage]
                if verboseEnabled {
                    let retryDump = makeRequestInputDump(
                        modelName: modelName,
                        instructions: options.instructions,
                        messages: retryMessages
                    )
                    verboseLog("🧠 retry_prompt_before_send=\n\(retryDump)")
                }
                do {
                    let retried = try await executionClient.sendConversation(
                        messages: retryMessages,
                        apiKey: apiKey,
                        model: modelName,
                        options: options
                    )
                    verboseLog("🧠 retry_raw_llm_response=\n\(retried.text)")
                    let retryViolations = invariantsEngine.violations(for: retried.text, invariants: resolvedInvariants)
                    verboseLog("🧠 retry_invariant_violations=\(retryViolations.isEmpty ? "none" : retryViolations.map { $0.description }.joined(separator: " | "))")
                    if retryViolations.isEmpty {
                        response = retried
                        violations = []
                    } else {
                        violations = retryViolations
                        chat.invariantViolations = retryViolations
                        chat.updatedAt = Date()
                        try? store.save(chat: chat)
                        throw OpenAIClientError.apiError("Invariant violations after retry: \(retryViolations.map { $0.description }.joined(separator: "; "))")
                    }
                } catch {
                    chat.invariantViolations = violations
                    chat.updatedAt = Date()
                    try? store.save(chat: chat)
                    throw error
                }
            } else if !violations.isEmpty {
                chat.invariantViolations = violations
            }

            chat.invariantViolations = usedMCPTools ? violations : []
            let activeMode = chat.taskContext?.conversationMode ?? .simpleChat
            let parsedResponse: ParsedLLMResponse? = activeMode == .structuredTask
                ? LLMResponseParser.parse(
                    response.text,
                    expectedProfile: chat.taskContext?.effectiveProfile
                )
                : nil
            verboseLog("🧠 response_parsing_path=\(activeMode == .simpleChat ? "plain_text" : "structured_json")")
            if let rawJSON = parsedResponse?.rawJSON {
                chat.lastRawJSONResponse = rawJSON
            } else if activeMode == .simpleChat {
                chat.lastRawJSONResponse = nil
            }
            let assistantVisibleText: String = {
                guard let parsedResponse else {
                    return response.text
                }
                if let scheduleResponse = parsedResponse.scheduleResponse {
                    return scheduleResponse.assistantMessage
                }
                if parsedResponse.envelope?.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                    return parsedResponse.envelope?.message ?? response.text
                }
                return response.text
            }()
            let turnID = UUID()
            chat.lastScheduleResponse = parsedResponse?.scheduleResponse
            executionOutcome.trace.finalAnswer = assistantVisibleText
            executionOutcome.trace.status = .success
            executionOutcome.trace.totalDurationMs = Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            chat.agentRunTraces.append(executionOutcome.trace)

            if var task = chat.taskContext {
                if task.conversationMode == .simpleChat {
                    task.lastUpdated = Date()
                } else if task.effectiveProfile == .schedule, let scheduleResponse = parsedResponse?.scheduleResponse {
                    task.expectedAction = scheduleResponse.intent == .createSchedule
                        ? "Schedule action prepared. MCP execution is not implemented yet."
                        : scheduleResponse.assistantMessage
                    task.lastUpdated = Date()
                } else if task.profileSelectionMode == .auto, let profile = parsedResponse?.envelope?.profile {
                    task.profileAutoDetected = profile
                    task.profile = task.effectiveProfile
                }
                if task.conversationMode == .structuredTask, task.effectiveProfile != .schedule {
                    let mappedArtifacts = mapArtifacts(
                        parsedResponse?.envelope?.artifacts ?? [],
                        stage: task.stage,
                        turnID: turnID
                    )
                    chat.appendArtifactsDeduplicated(mappedArtifacts)

                    var planArtifact = chat.planArtifact
                    var executionArtifact = chat.executionArtifact
                    var validationArtifact = chat.validationArtifact

                    let applyResult = TaskStateMachine.applyModelOutput(
                        responseText: parsedResponse?.controlJSON ?? response.text,
                        task: &task,
                        planArtifact: &planArtifact,
                        executionArtifact: &executionArtifact,
                        validationArtifact: &validationArtifact
                    )
                    if applyResult.parseFailed {
                        verboseLog("🧠 parse_error=\(applyResult.parseError ?? "unknown")")
                    } else {
                        verboseLog("🧠 parsed_stage_output=stage=\(task.stage.rawValue) expected_action=\(task.expectedAction) step=\(task.stepIndex)/\(task.stepTotal) plan_complete=\(task.isPlanComplete) ready_for_validation=\(task.isReadyForValidation) decision=\(task.validationDecision ?? "-")")
                    }

                    if applyResult.parseFailed {
                        state.planApproved = false
                        state.finishApproved = false
                    } else {
                        if task.stage == .planning,
                           task.isPlanComplete,
                           state.planApproved {
                            TaskStateMachine.applyUserAction(.approvePlan, task: &task)
                            state.planApproved = false
                        }
                        if task.stage == .validation,
                           task.validationDecision?.lowercased() == "pass",
                           state.finishApproved {
                            TaskStateMachine.applyUserAction(.finish, task: &task)
                            state.finishApproved = false
                        }
                    }
                    chat.planArtifact = planArtifact
                    chat.executionArtifact = executionArtifact
                    chat.validationArtifact = validationArtifact
                } else {
                    state.planApproved = false
                    state.finishApproved = false
                }
                chat.taskContext = task
            }

            let end = DispatchTime.now().uptimeNanoseconds
            let latencyMs = Int((end - start) / 1_000_000)

            let assistantMessage = Message(
                chatId: chat.id,
                role: .assistant,
                content: assistantVisibleText,
                inputTokens: response.usage.inputTokens,
                outputTokens: response.usage.outputTokens,
                totalTokens: response.usage.inputTokens + response.usage.outputTokens,
                latencyMs: latencyMs,
                grounding: MessageGrounding(snapshot: chat.lastRAGDebugSnapshot)
            )
            chat.appendMessageUsingCurrentStrategy(assistantMessage, strategy: strategyKind)

            var scheduledTaskBindingsChanged = false
            if let scheduleResponse = parsedResponse?.scheduleResponse {
                let bindingsBefore = chat.scheduledTaskBindings
                let followUpMessages = await executeScheduleActionIfNeeded(
                    scheduleResponse: scheduleResponse
                )
                scheduledTaskBindingsChanged = chat.scheduledTaskBindings != bindingsBefore
                for message in followUpMessages {
                    chat.appendMessageUsingCurrentStrategy(message, strategy: strategyKind)
                }
            }

            chat.updatedAt = Date()

            let costs = ModelCatalog.cost(
                inputTokens: response.usage.inputTokens,
                outputTokens: response.usage.outputTokens,
                modelName: modelName
            )

            let metrics = TurnMetrics(
                userMessageTokens: userMessageTokens,
                historyTokens: historyTokens,
                systemTokens: systemTokens,
                plannedInputTokens: plannedInputTokens,
                requestInputTokens: response.usage.inputTokens,
                responseOutputTokens: response.usage.outputTokens,
                totalTokens: response.usage.inputTokens + response.usage.outputTokens,
                costInput: costs?.input,
                costOutput: costs?.output,
                costTotal: costs?.total,
                modelName: modelName,
                tokenCountMode: mode.rawValue,
                isLocalEstimate: mode == .localEstimate,
                timestamp: timestamp,
                latencyMs: latencyMs,
                overflowPlanned: overflowPlanned,
                overflowError: false,
                errorDescription: nil
            )

            let turn = TurnRecord(
                id: turnID,
                userText: trimmed,
                requestInputDump: requestInputDump,
                responseText: response.text,
                rawError: nil,
                metrics: metrics
            )

            chat.turns.append(turn)
            try store.save(chat: chat)
            if scheduledTaskBindingsChanged {
                NotificationCenter.default.post(name: .scheduledTaskBindingsChanged, object: chat.id)
            }
            printLog(for: turn)

            return AgentResponse(
                fullText: assistantVisibleText,
                usageTokens: response.usage,
                modelId: modelName,
                turn: turn
            )
        } catch let error as AgentToolLoopError {
            let end = DispatchTime.now().uptimeNanoseconds
            let latencyMs = Int((end - start) / 1_000_000)
            let errorText = error.message
            let overflowError = isOverflowError(errorText)

            var trace = error.trace
            trace.status = .failure
            trace.totalDurationMs = latencyMs
            chat.agentRunTraces.append(trace)

            let costs = ModelCatalog.cost(
                inputTokens: plannedInputTokens,
                outputTokens: 0,
                modelName: modelName
            )

            let metrics = TurnMetrics(
                userMessageTokens: userMessageTokens,
                historyTokens: historyTokens,
                systemTokens: systemTokens,
                plannedInputTokens: plannedInputTokens,
                requestInputTokens: plannedInputTokens,
                responseOutputTokens: 0,
                totalTokens: plannedInputTokens,
                costInput: costs?.input,
                costOutput: costs?.output,
                costTotal: costs?.total,
                modelName: modelName,
                tokenCountMode: mode.rawValue,
                isLocalEstimate: mode == .localEstimate,
                timestamp: timestamp,
                latencyMs: latencyMs,
                overflowPlanned: overflowPlanned,
                overflowError: overflowError,
                errorDescription: errorText
            )

            let turn = TurnRecord(
                userText: trimmed,
                requestInputDump: requestInputDump,
                responseText: nil,
                rawError: errorText,
                metrics: metrics
            )
            chat.turns.append(turn)
            chat.updatedAt = Date()
            try? store.save(chat: chat)
            printLog(for: turn)

            throw OpenAIClientError.apiError(errorText)
        } catch {
            let end = DispatchTime.now().uptimeNanoseconds
            let latencyMs = Int((end - start) / 1_000_000)
            let errorText = (error as? OpenAIClientError)?.userMessage ?? error.localizedDescription
            let overflowError = isOverflowError(errorText)

            let costs = ModelCatalog.cost(
                inputTokens: plannedInputTokens,
                outputTokens: 0,
                modelName: modelName
            )

            let metrics = TurnMetrics(
                userMessageTokens: userMessageTokens,
                historyTokens: historyTokens,
                systemTokens: systemTokens,
                plannedInputTokens: plannedInputTokens,
                requestInputTokens: plannedInputTokens,
                responseOutputTokens: 0,
                totalTokens: plannedInputTokens,
                costInput: costs?.input,
                costOutput: costs?.output,
                costTotal: costs?.total,
                modelName: modelName,
                tokenCountMode: mode.rawValue,
                isLocalEstimate: mode == .localEstimate,
                timestamp: timestamp,
                latencyMs: latencyMs,
                overflowPlanned: overflowPlanned,
                overflowError: overflowError,
                errorDescription: errorText
            )

            let turn = TurnRecord(
                userText: trimmed,
                requestInputDump: requestInputDump,
                responseText: nil,
                rawError: errorText,
                metrics: metrics
            )
            chat.turns.append(turn)
            chat.updatedAt = Date()
            try? store.save(chat: chat)
            printLog(for: turn)

            throw error
        }
    }

    private func handleProjectHelpCommand(
        _ command: ProjectHelpCommand,
        userText: String,
        strategyKind: ContextStrategyKind
    ) async throws -> AgentResponse {
        let generationRuntime = activeGenerationRuntime()
        lastGenerationRuntimeForLogging = generationRuntime

        var workingChat = chat
        let userMessage = Message(chatId: chat.id, role: .user, content: userText)
        workingChat.appendMessageUsingCurrentStrategy(userMessage, strategy: strategyKind)
        chat = workingChat
        updateTitleIfNeeded(from: userText)

        let helpResponse = await ProjectHelpCommandHandler(
            ragService: ragService,
            mcpOrchestrator: mcpOrchestrator
        ).handle(
            command: command,
            client: generationRuntime.client,
            apiKey: generationRuntime.apiKey,
            generationBackend: generationRuntime.backend,
            generationModel: generationRuntime.modelName
        )

        chat.lastRAGContext = helpResponse.ragContext
        chat.lastRAGDebugSnapshot = helpResponse.snapshot

        let assistantMessage = Message(
            chatId: chat.id,
            role: .assistant,
            content: helpResponse.text,
            inputTokens: 0,
            outputTokens: 0,
            totalTokens: 0,
            latencyMs: 0,
            grounding: MessageGrounding(snapshot: helpResponse.snapshot)
        )
        chat.appendMessageUsingCurrentStrategy(assistantMessage, strategy: strategyKind)
        chat.agentRunTraces.append(makePlainChatTrace(userText: userText, responseText: helpResponse.text))
        chat.updatedAt = Date()

        let turn = TurnRecord(
            userText: userText,
            requestInputDump: "[PROJECT_HELP]\n\(userText)",
            responseText: helpResponse.text,
            rawError: nil,
            metrics: TurnMetrics(
                userMessageTokens: 0,
                historyTokens: 0,
                systemTokens: 0,
                plannedInputTokens: 0,
                requestInputTokens: 0,
                responseOutputTokens: 0,
                totalTokens: 0,
                costInput: nil,
                costOutput: nil,
                costTotal: nil,
                modelName: "project_help",
                tokenCountMode: "project_help",
                isLocalEstimate: true,
                timestamp: Date(),
                latencyMs: 0,
                overflowPlanned: false,
                overflowError: false,
                errorDescription: nil
            )
        )

        chat.turns.append(turn)
        try store.save(chat: chat)
        printLog(for: turn)

        return AgentResponse(
            fullText: helpResponse.text,
            usageTokens: LLMUsage(inputTokens: 0, outputTokens: 0),
            modelId: "project_help",
            turn: turn
        )
    }

    private func handleCodeReviewCommand(
        _ command: CodeReviewCommand,
        userText: String,
        strategyKind: ContextStrategyKind
    ) async throws -> AgentResponse {
        let generationRuntime = activeGenerationRuntime()
        lastGenerationRuntimeForLogging = generationRuntime

        var workingChat = chat
        let userMessage = Message(chatId: chat.id, role: .user, content: userText)
        workingChat.appendMessageUsingCurrentStrategy(userMessage, strategy: strategyKind)
        chat = workingChat
        updateTitleIfNeeded(from: userText)

        let reviewResponse = await CodeReviewCommandHandler(
            ragService: ragService,
            mcpOrchestrator: mcpOrchestrator
        ).handle(
            command: command,
            client: generationRuntime.client,
            apiKey: generationRuntime.apiKey,
            generationModel: generationRuntime.modelName
        )

        chat.lastRAGContext = reviewResponse.ragContext
        chat.lastRAGDebugSnapshot = nil
        chat.lastRawJSONResponse = nil
        chat.lastCodeReviewResult = reviewResponse.result

        let assistantMessage = Message(
            chatId: chat.id,
            role: .assistant,
            content: reviewResponse.text,
            inputTokens: 0,
            outputTokens: 0,
            totalTokens: 0,
            latencyMs: 0,
            grounding: nil
        )
        chat.appendMessageUsingCurrentStrategy(assistantMessage, strategy: strategyKind)
        chat.agentRunTraces.append(makePlainChatTrace(userText: userText, responseText: reviewResponse.text))
        chat.updatedAt = Date()

        let turn = TurnRecord(
            userText: userText,
            requestInputDump: "[CODE_REVIEW]\n\(userText)",
            responseText: reviewResponse.result?.markdownText ?? reviewResponse.text,
            rawError: nil,
            metrics: TurnMetrics(
                userMessageTokens: 0,
                historyTokens: 0,
                systemTokens: 0,
                plannedInputTokens: 0,
                requestInputTokens: 0,
                responseOutputTokens: 0,
                totalTokens: 0,
                costInput: nil,
                costOutput: nil,
                costTotal: nil,
                modelName: "code_review",
                tokenCountMode: "code_review",
                isLocalEstimate: true,
                timestamp: Date(),
                latencyMs: 0,
                overflowPlanned: false,
                overflowError: false,
                errorDescription: nil
            )
        )

        if let result = reviewResponse.result {
            chat.appendArtifactsDeduplicated([
                TaskArtifact(
                    id: "review-\(turn.id.uuidString)",
                    type: .summary,
                    title: "Code Review",
                    stage: chat.taskContext?.stage ?? .planning,
                    content: result.summary,
                    items: result.changedFiles,
                    language: "markdown",
                    createdAt: Date(),
                    sourceTurnID: turn.id
                )
            ])
        }

        chat.turns.append(turn)
        try store.save(chat: chat)
        printLog(for: turn)

        return AgentResponse(
            fullText: reviewResponse.text,
            usageTokens: LLMUsage(inputTokens: 0, outputTokens: 0),
            modelId: "code_review",
            turn: turn
        )
    }

    private func handleFileAssistantCommand(
        _ command: FileAssistantCommand,
        userText: String,
        strategyKind: ContextStrategyKind
    ) async throws -> AgentResponse {
        let generationRuntime = activeGenerationRuntime()
        lastGenerationRuntimeForLogging = generationRuntime

        var workingChat = chat
        let userMessage = Message(chatId: chat.id, role: .user, content: userText)
        workingChat.appendMessageUsingCurrentStrategy(userMessage, strategy: strategyKind)
        chat = workingChat
        updateTitleIfNeeded(from: userText)

        let response = await FileAssistantCommandHandler(
            mcpOrchestrator: mcpOrchestrator
        ).handle(
            command: command,
            client: generationRuntime.client,
            apiKey: generationRuntime.apiKey,
            generationModel: generationRuntime.modelName
        )

        chat.lastRawJSONResponse = nil
        chat.lastCodeReviewResult = nil
        chat.lastScheduleResponse = nil
        chat.lastFileAssistantResult = response.result

        let assistantMessage = Message(
            chatId: chat.id,
            role: .assistant,
            content: response.text,
            inputTokens: 0,
            outputTokens: 0,
            totalTokens: 0,
            latencyMs: 0,
            grounding: nil
        )
        chat.appendMessageUsingCurrentStrategy(assistantMessage, strategy: strategyKind)
        chat.agentRunTraces.append(response.trace)
        chat.appendArtifactsDeduplicated(response.artifacts)
        chat.updatedAt = Date()

        let turn = TurnRecord(
            userText: userText,
            requestInputDump: "[FILE_ASSISTANT]\n\(userText)",
            responseText: response.text,
            rawError: nil,
            metrics: TurnMetrics(
                userMessageTokens: 0,
                historyTokens: 0,
                systemTokens: 0,
                plannedInputTokens: 0,
                requestInputTokens: 0,
                responseOutputTokens: 0,
                totalTokens: 0,
                costInput: nil,
                costOutput: nil,
                costTotal: nil,
                modelName: "file_assistant",
                tokenCountMode: "file_assistant",
                isLocalEstimate: true,
                timestamp: Date(),
                latencyMs: 0,
                overflowPlanned: false,
                overflowError: false,
                errorDescription: nil
            )
        )

        chat.turns.append(turn)
        try store.save(chat: chat)
        printLog(for: turn)

        return AgentResponse(
            fullText: response.text,
            usageTokens: LLMUsage(inputTokens: 0, outputTokens: 0),
            modelId: "file_assistant",
            turn: turn
        )
    }

    func runComparison(prompt overridePrompt: String? = nil) async throws -> [BenchmarkEntry] {
        syncChatStateFromStore()
        let promptText = (overridePrompt?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? chat.messages.last(where: { $0.role == .user })?.content

        guard let promptText, !promptText.isEmpty else {
            throw OpenAIClientError.requestFailed
        }

        let runtime = activeGenerationRuntime()
        try validateGenerationRuntime(runtime)
        logGenerationRoute(
            scope: "context_compare",
            runtime: runtime,
            extra: "rag_enabled=\(chat.isRAGEnabled) selected_backend=\(chat.ragSettings.generationBackend.rawValue)"
        )
        let apiKey = runtime.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if runtime.client.capabilities.requiresAPIKey, apiKey.isEmpty {
            throw OpenAIClientError.missingAPIKey
        }

        let model = runtime.modelName
        let options = buildOptionsFromSettings(for: chat.taskContext?.effectiveProfile)
        let keepLastN = AppSettings.keepLastN()
        let chunkSize = AppSettings.summarizeChunkSize()
        let runID = UUID()

        let pending = Message(chatId: chat.id, role: .user, content: promptText)
        let initialFullSnapshot = PromptSnapshotBuilder.build(
            chat: chat,
            pendingUserMessage: pending,
            mode: .fullHistory,
            model: model,
            instructions: options.instructions,
            keepLastN: keepLastN,
            chunkSize: chunkSize,
            estimatedInputTokens: nil
        )
        let initialCompressedSnapshot = PromptSnapshotBuilder.build(
            chat: chat,
            pendingUserMessage: pending,
            mode: .compressed,
            model: model,
            instructions: options.instructions,
            keepLastN: keepLastN,
            chunkSize: chunkSize,
            estimatedInputTokens: nil
        )

        struct RunResult {
            let mode: ChatRequestMode
            let responseText: String?
            let inputTokens: Int
            let outputTokens: Int
            let totalTokens: Int
            let latencyMs: Int
            let payloadMessageCount: Int
            let summaryBlocksUsed: Int
            let errorDescription: String?
        }

        var runResults: [RunResult] = []

        for mode in [ChatRequestMode.fullHistory, ChatRequestMode.compressed] {
            let payload = ContextPromptBuilder.build(
                chat: chat,
                pendingUserMessage: pending,
                mode: mode,
                keepLastN: keepLastN
            )

            let started = DispatchTime.now().uptimeNanoseconds

            do {
                let response = try await runtime.client.sendConversation(
                    messages: payload.messages,
                    apiKey: apiKey,
                    model: model,
                    options: options
                )
                let ended = DispatchTime.now().uptimeNanoseconds
                let latencyMs = Int((ended - started) / 1_000_000)

                runResults.append(RunResult(
                    mode: mode,
                    responseText: response.text,
                    inputTokens: response.usage.inputTokens,
                    outputTokens: response.usage.outputTokens,
                    totalTokens: response.usage.inputTokens + response.usage.outputTokens,
                    latencyMs: latencyMs,
                    payloadMessageCount: payload.messages.count,
                    summaryBlocksUsed: payload.summaryBlocksUsed,
                    errorDescription: nil
                ))
            } catch {
                let ended = DispatchTime.now().uptimeNanoseconds
                let latencyMs = Int((ended - started) / 1_000_000)
                let message = (error as? OpenAIClientError)?.userMessage ?? error.localizedDescription
                runResults.append(RunResult(
                    mode: mode,
                    responseText: nil,
                    inputTokens: 0,
                    outputTokens: 0,
                    totalTokens: 0,
                    latencyMs: latencyMs,
                    payloadMessageCount: payload.messages.count,
                    summaryBlocksUsed: payload.summaryBlocksUsed,
                    errorDescription: message
                ))
            }
        }

        let fullInputTokens = runResults.first(where: { $0.mode == .fullHistory && $0.errorDescription == nil })?.inputTokens
        let compressedInputTokens = runResults.first(where: { $0.mode == .compressed && $0.errorDescription == nil })?.inputTokens
        let fullSnapshot = initialFullSnapshot.withEstimatedInputTokens(fullInputTokens)
        let compressedSnapshot = initialCompressedSnapshot.withEstimatedInputTokens(compressedInputTokens)

        let results = runResults.map { result in
            BenchmarkEntry(
                comparisonRunID: runID,
                chatId: chat.id,
                mode: result.mode,
                model: model,
                promptText: promptText,
                responseText: result.responseText,
                inputTokens: result.inputTokens,
                outputTokens: result.outputTokens,
                totalTokens: result.totalTokens,
                latencyMs: result.latencyMs,
                payloadMessageCount: result.payloadMessageCount,
                summaryBlocksUsed: result.summaryBlocksUsed,
                errorDescription: result.errorDescription,
                fullSnapshot: fullSnapshot,
                compressedSnapshot: compressedSnapshot
            )
        }

        chat.benchmarkEntries.append(contentsOf: results)
        chat.updatedAt = Date()
        try store.save(chat: chat)

        return results
    }

    func runRAGComparison(prompt overridePrompt: String? = nil) async throws -> RAGComparisonRun {
        syncChatStateFromStore()
        let promptText = (overridePrompt?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? chat.messages.last(where: { $0.role == .user })?.content

        guard let promptText, !promptText.isEmpty else {
            throw OpenAIClientError.requestFailed
        }

        guard chat.isRAGEnabled else {
            throw OpenAIClientError.apiError("Enable RAG for this chat before running backend comparison.")
        }

        let retrievalRuntime = activeGenerationRuntime()
        let ragPayload = await retrieveKnowledgeBaseContext(for: promptText, generationRuntime: retrievalRuntime)
        chat.lastRAGContext = ragPayload.context
        chat.lastRAGDebugSnapshot = ragPayload.debugSnapshot

        let options = buildOptionsFromSettings(for: chat.taskContext?.effectiveProfile)
        let requestMessages = buildRAGComparisonMessages(
            prompt: promptText,
            knowledgeBaseContext: ragPayload.context,
            options: options
        )

        var attempts: [RAGComparisonAttempt] = []
        for backend in RAGGenerationBackend.allCases {
            let runtime = generationRuntime(for: backend)
            logGenerationRoute(
                scope: "rag_compare_\(backend.rawValue)",
                runtime: runtime,
                extra: "shared_retrieval_query=\"\(summarizeForLog(ragPayload.debugSnapshot?.retrievalQuery ?? promptText))\""
            )
            let started = DispatchTime.now().uptimeNanoseconds

            do {
                try validateGenerationRuntime(runtime)
            } catch {
                let message = (error as? OpenAIClientError)?.userMessage ?? error.localizedDescription
                attempts.append(
                    RAGComparisonAttempt(
                        backend: backend,
                        model: runtime.modelName,
                        answer: nil,
                        generationLatencyMs: 0,
                        pipelineLatencyMs: ragPayload.retrievalLatencyMs,
                        inputTokens: 0,
                        outputTokens: 0,
                        totalTokens: 0,
                        succeeded: false,
                        errorSummary: message
                    )
                )
                continue
            }

            if runtime.client.capabilities.requiresAPIKey,
               (runtime.apiKey?.isEmpty ?? true) {
                attempts.append(
                    RAGComparisonAttempt(
                        backend: backend,
                        model: runtime.modelName,
                        answer: nil,
                        generationLatencyMs: 0,
                        pipelineLatencyMs: ragPayload.retrievalLatencyMs,
                        inputTokens: 0,
                        outputTokens: 0,
                        totalTokens: 0,
                        succeeded: false,
                        errorSummary: OpenAIClientError.missingAPIKey.userMessage
                    )
                )
                continue
            }

            do {
                let response = try await runtime.client.sendConversation(
                    messages: requestMessages,
                    apiKey: runtime.apiKey,
                    model: runtime.modelName,
                    options: options
                )
                let generationLatencyMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                let trimmedAnswer = response.text.trimmingCharacters(in: .whitespacesAndNewlines)

                attempts.append(
                    RAGComparisonAttempt(
                        backend: backend,
                        model: runtime.modelName,
                        answer: trimmedAnswer,
                        generationLatencyMs: generationLatencyMs,
                        pipelineLatencyMs: ragPayload.retrievalLatencyMs + generationLatencyMs,
                        inputTokens: response.usage.inputTokens,
                        outputTokens: response.usage.outputTokens,
                        totalTokens: response.usage.inputTokens + response.usage.outputTokens,
                        succeeded: !trimmedAnswer.isEmpty,
                        errorSummary: trimmedAnswer.isEmpty ? OpenAIClientError.missingOutput.userMessage : nil,
                        emptyResponse: trimmedAnswer.isEmpty
                    )
                )
            } catch {
                let generationLatencyMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                let message = (error as? OpenAIClientError)?.userMessage ?? error.localizedDescription
                attempts.append(
                    RAGComparisonAttempt(
                        backend: backend,
                        model: runtime.modelName,
                        answer: nil,
                        generationLatencyMs: generationLatencyMs,
                        pipelineLatencyMs: ragPayload.retrievalLatencyMs + generationLatencyMs,
                        inputTokens: 0,
                        outputTokens: 0,
                        totalTokens: 0,
                        succeeded: false,
                        errorSummary: message
                    )
                )
            }
        }

        let run = RAGComparisonRun(
            chatId: chat.id,
            query: promptText,
            retrievalQuery: ragPayload.debugSnapshot?.retrievalQuery,
            rewrittenQuery: ragPayload.debugSnapshot?.rewrittenQuery,
            generationContext: ragPayload.context,
            retrievalLatencyMs: ragPayload.retrievalLatencyMs,
            retrievalResultCount: ragPayload.debugSnapshot?.resultCount ?? ragPayload.response?.results.count ?? 0,
            attempts: attempts
        )
        chat.ragComparisonRuns.append(run)
        chat.updatedAt = Date()
        try store.save(chat: chat)
        return run
    }

    func makePromptSnapshots(prompt overridePrompt: String? = nil) throws -> (full: PromptSnapshot, compressed: PromptSnapshot, requestID: UUID) {
        syncChatStateFromStore()
        let promptText = (overridePrompt?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? chat.messages.last(where: { $0.role == .user })?.content

        guard let promptText, !promptText.isEmpty else {
            throw OpenAIClientError.requestFailed
        }

        let model = activeGenerationRuntime().modelName
        let options = buildOptionsFromSettings(for: chat.taskContext?.effectiveProfile)
        let keepLastN = AppSettings.keepLastN()
        let chunkSize = AppSettings.summarizeChunkSize()
        let pending = Message(chatId: chat.id, role: .user, content: promptText)

        let full = PromptSnapshotBuilder.build(
            chat: chat,
            pendingUserMessage: pending,
            mode: .fullHistory,
            model: model,
            instructions: options.instructions,
            keepLastN: keepLastN,
            chunkSize: chunkSize,
            estimatedInputTokens: nil
        )

        let compressed = PromptSnapshotBuilder.build(
            chat: chat,
            pendingUserMessage: pending,
            mode: .compressed,
            model: model,
            instructions: options.instructions,
            keepLastN: keepLastN,
            chunkSize: chunkSize,
            estimatedInputTokens: nil
        )

        return (full, compressed, UUID())
    }

    private func buildRAGComparisonMessages(
        prompt: String,
        knowledgeBaseContext: String?,
        options: Options
    ) -> [Message] {
        let pendingUserMessage = Message(chatId: chat.id, role: .user, content: prompt)
        let assembler = PromptAssembler(projectStore: projectStore, userMemoryStore: userMemoryStore)
        let taskContext = chat.taskContext
        let conversationMode = taskContext?.conversationMode ?? .simpleChat

        return assembler.assemble(
            chat: chat,
            sessionMessages: chat.messages,
            currentUserMessage: pendingUserMessage,
            baseInstructions: joinSystemBase(
                instructions: options.instructions,
                systemParts: [chat.systemInstructions]
            ),
            knowledgeBaseContext: knowledgeBaseContext,
            taskContext: taskContext,
            includeTaskState: conversationMode == .structuredTask,
            planArtifact: chat.planArtifact,
            executionArtifact: chat.executionArtifact,
            validationArtifact: chat.validationArtifact,
            invariants: loadResolvedInvariants(for: chat),
            invariantEnforcementMode: AppSettings.invariantEnforcementMode()
        ).messages
    }

    func updateRAGComparisonRun(
        id: UUID,
        preferredBackend: RAGGenerationBackend?,
        notes: String
    ) throws {
        guard let index = chat.ragComparisonRuns.firstIndex(where: { $0.id == id }) else { return }
        chat.ragComparisonRuns[index].preferredBackend = preferredBackend
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        chat.ragComparisonRuns[index].notes = trimmedNotes.isEmpty ? nil : trimmedNotes
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func factsList() -> [(String, String)] {
        let facts = chat.factsMemory?.facts ?? [:]
        return facts.keys.sorted().map { ($0, facts[$0] ?? "") }
    }

    func initializeBranchingIfNeeded() throws {
        chat.ensureBranchStateInitialized()
        chat.messages = chat.currentBranchMessages()
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func createCheckpoint() throws -> UUID? {
        chat.ensureBranchStateInitialized()
        let checkpoint = chat.createCheckpoint()
        chat.updatedAt = Date()
        try store.save(chat: chat)
        return checkpoint
    }

    func createBranchFromCheckpoint(checkpointId: UUID, name: String) throws -> UUID? {
        chat.ensureBranchStateInitialized()
        let branchId = chat.createBranchFromCheckpoint(checkpointId: checkpointId, name: name)
        chat.updatedAt = Date()
        try store.save(chat: chat)
        return branchId
    }

    @discardableResult
    func switchBranch(_ branchId: UUID) throws -> Bool {
        let switched = chat.switchBranch(branchId)
        if switched {
            chat.updatedAt = Date()
            try store.save(chat: chat)
        }
        return switched
    }

    func listCheckpoints() -> [(UUID, UUID)] {
        let checkpoints = chat.branchState?.checkpoints ?? [:]
        return checkpoints.keys.sorted(by: { $0.uuidString < $1.uuidString }).map { ($0, checkpoints[$0] ?? UUID()) }
    }

    func pauseTask() throws {
        ensureTaskContext()
        guard var task = chat.taskContext else { return }
        TaskStateMachine.pause(&task, paused: true)
        chat.taskContext = task
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func ensureTaskContextInitialized() throws {
        ensureTaskContext()
        if var task = chat.taskContext {
            if task.profileAutoDetected == nil {
                task.profileAutoDetected = .simple
            }
            task.profile = task.effectiveProfile
            synchronizeTaskContextForConversationMode(&task)
            task.lastUpdated = Date()
            chat.taskContext = task
        }
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func resumeTask() throws {
        ensureTaskContext()
        guard var task = chat.taskContext else { return }
        TaskStateMachine.pause(&task, paused: false)
        chat.taskContext = task
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func approvePlan() throws {
        ensureTaskContext()
        guard var task = chat.taskContext else { return }
        state.planApproved = true
        TaskStateMachine.applyUserAction(.approvePlan, task: &task)
        chat.taskContext = task
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func finishTask() throws {
        ensureTaskContext()
        guard var task = chat.taskContext else { return }
        state.finishApproved = true
        TaskStateMachine.applyUserAction(.finish, task: &task)
        chat.taskContext = task
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func setProfileAuto() throws {
        ensureTaskContext()
        guard var task = chat.taskContext else { return }
        task.profileSelectionMode = .auto
        task.profileManuallySelected = nil
        let hint = chat.messages.last(where: { $0.role == .user })?.content ?? task.taskTitle
        task.profileAutoDetected = TaskProfileDetector.detectProfileSync(for: hint)
        task.profile = task.effectiveProfile
        synchronizeTaskContextForConversationMode(&task)
        task.lastUpdated = Date()
        chat.taskContext = task
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func setManualProfile(_ profile: TaskProfile) throws {
        ensureTaskContext()
        guard var task = chat.taskContext else { return }
        task.profileSelectionMode = .manual
        task.profileManuallySelected = profile
        task.profile = task.effectiveProfile
        synchronizeTaskContextForConversationMode(&task)
        task.lastUpdated = Date()
        chat.taskContext = task
        chat.updatedAt = Date()
        try store.save(chat: chat)
    }

    func runStrategyBenchmarkScenario() async -> [StrategyBenchmarkResult] {
        let scenario = Self.benchmarkScenario12Messages()
        var results: [StrategyBenchmarkResult] = []
        let baseline = chat

        for strategy in ContextStrategyKind.allCases {
            chat = baseline
            try? store.save(chat: chat)

            var totalInput = 0
            var totalOutput = 0
            var totalCost: Double = 0
            var errors: [String] = []
            var step10: String?
            var step12: String?
        let model = AppSettings.activeLLMModel()

            for (index, prompt) in scenario.enumerated() {
                do {
                    let response = try await send(
                        userText: prompt,
                        strategyOverride: strategy,
                        windowSizeOverride: AppSettings.contextWindowSize()
                    )
                    totalInput += response.usageTokens.inputTokens
                    totalOutput += response.usageTokens.outputTokens
                    totalCost += response.turn.metrics.costTotal ?? 0
                    if index == 9 { step10 = response.fullText }
                    if index == 11 { step12 = response.fullText }
                } catch let error as OpenAIClientError {
                    errors.append(error.userMessage)
                } catch {
                    errors.append(error.localizedDescription)
                }
            }

            results.append(
                StrategyBenchmarkResult(
                    strategy: strategy,
                    model: model,
                    totalInputTokens: totalInput,
                    totalOutputTokens: totalOutput,
                    totalTokens: totalInput + totalOutput,
                    totalCostUSD: totalCost > 0 ? totalCost : nil,
                    finalResponseStep10: step10,
                    finalResponseStep12: step12,
                    errors: errors
                )
            )
        }

        chat = baseline
        try? store.save(chat: chat)
        return results
    }

    private func runAutoCompressionIfNeeded(apiKey: String) async {
        guard AppSettings.contextCompressionEnabled() else {
            return
        }

        let blocks = await contextCompressor.compressIfNeeded(
            chat: chat,
            keepLastN: AppSettings.keepLastN(),
            summarizeChunkSize: AppSettings.summarizeChunkSize(),
            summaryModel: AppSettings.summaryModel(),
            summaryMaxTokens: AppSettings.summaryMaxTokens(),
            client: client,
            apiKey: apiKey
        )

        guard !blocks.isEmpty else {
            return
        }

        chat.summaryBlocks.append(contentsOf: blocks)
        chat.updatedAt = Date()
        try? store.save(chat: chat)
    }

    private func historyMessagesForMetrics(mode: ChatRequestMode, keepLastN: Int) -> [Message] {
        switch mode {
        case .fullHistory:
            return chat.messages
        case .compressed:
            return Array(chat.messages.suffix(max(0, keepLastN)))
        }
    }

    private func buildRequestMode() -> ChatRequestMode {
        AppSettings.contextCompressionEnabled() ? .compressed : .fullHistory
    }

    private func updateTitleIfNeeded(from userText: String) {
        if chat.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || chat.title == "New Chat" {
            let maxLength = 40
            let clean = userText.replacingOccurrences(of: "\n", with: " ")
            if clean.count <= maxLength {
                chat.title = clean
            } else {
                let index = clean.index(clean.startIndex, offsetBy: maxLength)
                chat.title = String(clean[..<index]) + "..."
            }
        }
    }

    private func buildOptionsFromSettings(for effectiveProfile: TaskProfile?) -> Options {
        let stopMarker = AppSettings.stopMarker()
        let preset = AppSettings.instructionPreset().instructionsString
        let format: Options.Format = effectiveProfile == .schedule
            ? .jsonSchema(name: "schedule_response", schema: scheduleResponseSchema(), strict: true)
            : .plainText

        return Options(
            format: format,
            stopMarker: stopMarker,
            instructions: preset,
            generation: AppSettings.generationConfig()
        )
    }

    private func ensureTaskContext() {
        guard chat.taskContext == nil else { return }
        let fallbackTitle: String = {
            let trimmed = chat.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || trimmed == "New Chat" ? "Task" : trimmed
        }()
        chat.taskContext = TaskContext(
            taskTitle: fallbackTitle,
            stage: .planning,
            stepIndex: 0,
            stepTotal: 0,
            plan: [],
            done: [],
            current: "",
            expectedAction: "",
            isPaused: false
        )
    }

    private func updateProfileForCurrentInput(_ userInput: String) async {
        guard var task = chat.taskContext else { return }
        switch task.profileSelectionMode {
        case .auto:
            let detected = await profileDetector.detectProfile(for: userInput)
            task.profileAutoDetected = detected
            task.profile = task.effectiveProfile
        case .manual:
            task.profile = task.effectiveProfile
        }
        synchronizeTaskContextForConversationMode(&task)
        task.lastUpdated = Date()
        chat.taskContext = task
    }

    private func synchronizeTaskContextForConversationMode(_ task: inout TaskContext) {
        switch task.conversationMode {
        case .simpleChat:
            task.expectedAction = ""
            task.isPlanComplete = false
            task.isReadyForValidation = false
            task.validationDecision = nil
            task.isPaused = false
            task.pausedAt = nil
        case .structuredTask:
            if task.stage == .planning && task.expectedAction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                task.expectedAction = "Prepare a plan."
            }
        }
    }

    private func profileInstruction(for taskContext: TaskContext?) -> String? {
        guard let taskContext, taskContext.conversationMode == .structuredTask else {
            return nil
        }
        return TaskProfileInstructionProvider.instruction(for: taskContext.effectiveProfile)
    }

    private func stagePrompt(for taskContext: TaskContext?) -> String? {
        guard let taskContext, taskContext.conversationMode == .structuredTask else {
            return nil
        }
        guard taskContext.effectiveProfile != .schedule else {
            return nil
        }
        return StagePromptFactory.prompt(
            for: taskContext.stage,
            effectiveProfile: taskContext.effectiveProfile,
            profileSource: taskContext.profileSelectionMode
        )
    }

    private func executeScheduleActionIfNeeded(
        scheduleResponse: ScheduleLLMResponse
    ) async -> [Message] {
        guard scheduleResponse.intent == .createSchedule else {
            return []
        }

        let result = await scheduleExecutor.execute(scheduleResponse: scheduleResponse, chatID: chat.id)
        switch result {
        case .success(let outcome):
            if let binding = outcome.binding {
                chat.upsertScheduledTaskBinding(binding)
            }
            if var task = chat.taskContext {
                task.expectedAction = outcome.assistantFollowUpMessage ?? "Scheduled task created."
                task.lastUpdated = Date()
                chat.taskContext = task
            }
            if let feedback = outcome.assistantFollowUpMessage, !feedback.isEmpty {
                return [Message(chatId: chat.id, role: .system, content: feedback)]
            }
            return []
        case .failure(let error):
            let text = error.localizedDescription.isEmpty
                ? "Failed to create scheduled task."
                : error.localizedDescription
            verboseLog("🧠 schedule_execution_error=\(text)")
            if var task = chat.taskContext {
                task.expectedAction = text
                task.lastUpdated = Date()
                chat.taskContext = task
            }
            return [Message(chatId: chat.id, role: .system, content: text)]
        }
    }

    private func makePlainChatTrace(userText: String, responseText: String) -> AgentRunTrace {
        var trace = AgentRunTrace(userText: userText)
        trace.steps.append(
            AgentExecutionTraceStep(
                stepIndex: 1,
                actionType: .finalAnswer,
                resultSummary: responseText.condensedSummary(limit: 200),
                durationMs: 0,
                status: .success
            )
        )
        return trace
    }

    private func executeModelLoop(
        client: any LLMClient,
        messages: [Message],
        apiKey: String,
        modelName: String,
        options: Options,
        userText: String
    ) async throws -> ToolLoopOutcome {
        let availableTools = await mcpOrchestrator.availableTools()
        let toolDefinitions = availableTools.map { descriptor in
            LLMToolDefinition(
                name: descriptor.name,
                description: descriptor.description,
                parameters: descriptor.inputSchema ?? .object([
                    "type": .string("object"),
                    "properties": .object([:])
                ])
            )
        }
        verboseLog(
            "🧠 mcp_tools_available count=\(availableTools.count) names=[\(availableTools.map(\.name).joined(separator: ", "))]"
        )

        var trace = AgentRunTrace(userText: userText)
        var responseID: String?
        var input: LLMInput = .conversation(messages)
        var totalInputTokens = 0
        var totalOutputTokens = 0
        var nextStepIndex = 1

        for _ in 0..<8 {
            let modelResponse = try await client.sendToolConversation(
                input: input,
                previousResponseID: responseID,
                apiKey: apiKey,
                model: modelName,
                options: options,
                tools: toolDefinitions
            )

            totalInputTokens += modelResponse.usage.inputTokens
            totalOutputTokens += modelResponse.usage.outputTokens
            responseID = modelResponse.responseID

            if modelResponse.toolCalls.isEmpty {
                let finalText = modelResponse.text.trimmingCharacters(in: .whitespacesAndNewlines)
                trace.steps.append(
                    AgentExecutionTraceStep(
                        stepIndex: nextStepIndex,
                        actionType: .finalAnswer,
                        resultSummary: finalText.condensedSummary(limit: 200),
                        durationMs: 0,
                        status: .success
                    )
                )

                return ToolLoopOutcome(
                    response: LLMResponse(
                        text: finalText,
                        usage: LLMUsage(
                            inputTokens: totalInputTokens,
                            outputTokens: totalOutputTokens
                        )
                    ),
                    trace: trace
                )
            }

            var toolOutputs: [LLMToolOutput] = []

            for toolCall in modelResponse.toolCalls {
                let executionStart = DispatchTime.now().uptimeNanoseconds
                let argumentSummary = toolCall.arguments.condensedSummary(limit: 120)

                do {
                    let arguments = try RawJSONValue.parseObjectString(toolCall.arguments)
                    let execution = try await mcpOrchestrator.executeTool(
                        namedPublicName: toolCall.name,
                        arguments: arguments
                    )

                    toolOutputs.append(
                        LLMToolOutput(
                            callID: toolCall.callID,
                            output: execution.result.modelOutputText
                        )
                    )

                    trace.steps.append(
                        AgentExecutionTraceStep(
                            stepIndex: nextStepIndex,
                            actionType: .toolCall,
                            toolName: toolCall.name,
                            routedServerName: execution.serverName,
                            argumentsSummary: argumentSummary,
                            resultSummary: execution.result.summaryText,
                            durationMs: execution.durationMs,
                            status: .success
                        )
                    )
                } catch {
                    let end = DispatchTime.now().uptimeNanoseconds
                    let durationMs = Int((end - executionStart) / 1_000_000)
                    let errorMessage = error.localizedDescription
                    let errorOutput = "{\"ok\":false,\"error\":\(jsonEscapedString(errorMessage))}"

                    toolOutputs.append(
                        LLMToolOutput(
                            callID: toolCall.callID,
                            output: errorOutput
                        )
                    )

                    trace.steps.append(
                        AgentExecutionTraceStep(
                            stepIndex: nextStepIndex,
                            actionType: .toolCall,
                            toolName: toolCall.name,
                            routedServerName: nil,
                            argumentsSummary: argumentSummary,
                            resultSummary: errorMessage.condensedSummary(limit: 160),
                            durationMs: durationMs,
                            status: .failure,
                            detail: errorMessage
                        )
                    )
                }

                nextStepIndex += 1
            }

            input = .toolOutputs(toolOutputs)
        }

        trace.steps.append(
            AgentExecutionTraceStep(
                stepIndex: nextStepIndex,
                actionType: .error,
                resultSummary: "Reached maximum tool iterations.",
                durationMs: 0,
                status: .failure,
                detail: "The agent hit the MCP step limit before producing a final answer."
            )
        )
        throw AgentToolLoopError(
            message: "Reached MCP tool step limit (8) before a final answer.",
            trace: trace
        )
    }

    private func scheduleResponseSchema() -> JSONValue {
        .object([
            "type": .string("object"),
            "additionalProperties": .bool(false),
            "properties": .object([
                "intent": .object([
                    "type": .string("string"),
                    "enum": .array([
                        .string(ScheduleIntent.createSchedule.rawValue),
                        .string(ScheduleIntent.notSchedule.rawValue)
                    ])
                ]),
                "assistantMessage": .object([
                    "type": .string("string")
                ]),
                "schedule": .object([
                    "type": .array([.string("object"), .string("null")]),
                    "additionalProperties": .bool(false),
                    "properties": .object([
                        "kind": .object([
                            "type": .string("string"),
                            "enum": .array(ScheduleKind.allCases.map { .string($0.rawValue) })
                        ]),
                        "title": .object([
                            "type": .string("string")
                        ]),
                        "prompt": .object([
                            "type": .string("string")
                        ]),
                        "intervalMinutes": .object([
                            "type": .array([.string("integer"), .string("null")])
                        ]),
                        "runAt": .object([
                            "type": .array([.string("string"), .string("null")])
                        ]),
                        "parameters": .object([
                            "type": .string("array"),
                            "items": .object([
                                "type": .string("object"),
                                "additionalProperties": .bool(false),
                                "properties": .object([
                                    "key": .object([
                                        "type": .string("string")
                                    ]),
                                    "valueType": .object([
                                        "type": .string("string"),
                                        "enum": .array(ScheduleParameterValueType.allCases.map { .string($0.rawValue) })
                                    ]),
                                    "stringValue": .object([
                                        "type": .array([.string("string"), .string("null")])
                                    ]),
                                    "numberValue": .object([
                                        "type": .array([.string("number"), .string("null")])
                                    ]),
                                    "boolValue": .object([
                                        "type": .array([.string("boolean"), .string("null")])
                                    ]),
                                    "jsonValue": .object([
                                        "type": .array([.string("string"), .string("null")])
                                    ])
                                ]),
                                "required": .array([
                                    .string("key"),
                                    .string("valueType"),
                                    .string("stringValue"),
                                    .string("numberValue"),
                                    .string("boolValue"),
                                    .string("jsonValue")
                                ])
                            ])
                        ])
                    ]),
                    "required": .array([
                        .string("kind"),
                        .string("title"),
                        .string("prompt"),
                        .string("intervalMinutes"),
                        .string("runAt"),
                        .string("parameters")
                    ])
                ])
            ]),
            "required": .array([
                .string("intent"),
                .string("assistantMessage"),
                .string("schedule")
            ])
        ])
    }

    private func mapArtifacts(
        _ payloads: [LLMResponseEnvelope.LLMArtifactPayload],
        stage: TaskStage,
        turnID: UUID
    ) -> [TaskArtifact] {
        payloads.map { payload in
            TaskArtifact(
                id: payload.id ?? UUID().uuidString,
                type: payload.type,
                title: payload.title,
                stage: stage,
                content: payload.content,
                items: payload.items,
                language: payload.language,
                createdAt: Date(),
                sourceTurnID: turnID
            )
        }
    }

    private func loadResolvedInvariants(for chat: Chat) -> [AnyInvariant] {
        if let override = chat.invariantsOverride {
            return override
        }
        guard let projectId = chat.projectId,
              let project = try? projectStore.loadProject(id: projectId) else {
            return []
        }
        return project.invariants
    }

    private func tokenCountModeFromSettings() -> TokenCountMode {
        switch AppSettings.tokenCounterMode() {
        case .remotePreflight:
            return .remotePreflight
        case .localEstimate:
            return .localEstimate
        }
    }

    private func appOverflowHandlingSetting() -> OverflowHandling {
        switch AppSettings.overflowSendMode() {
        case .blockBeforeSend:
            return .blockBeforeSend
        case .allowSendToShowBreak:
            return .allowSendToShowBreak
        }
    }

    private func counterForPlanner(
        counter: any TokenCounter,
        mode: TokenCountMode
    ) -> any TokenCounter {
        FallbackTokenCounter(primary: counter, fallback: remoteTokenCounter, mode: mode)
    }

    private func joinSystemBase(instructions: String?, systemParts: [String]) -> String? {
        let parts = ([instructions] + systemParts)
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: "\n\n")
    }

    private func resolvedMemoryModes(for chat: Chat) -> (wm: WorkingMemoryMode, lt: LongTermMemoryMode) {
        if let projectId = chat.projectId,
           let project = try? projectStore.loadProject(id: projectId) {
            return (
                chat.workingMemoryModeOverride ?? project.defaultWorkingMemoryMode,
                chat.longTermMemoryModeOverride ?? project.defaultLongTermMemoryMode
            )
        }
        return (
            chat.workingMemoryModeOverride ?? .off,
            chat.longTermMemoryModeOverride ?? .off
        )
    }

    private func requestMessages(systemParts: [String], payloadMessages: [Message]) -> [Message] {
        let systemMessages = systemParts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { Message(role: .system, content: $0) }
        return systemMessages + payloadMessages
    }

    private func makeRequestInputDump(modelName: String, instructions: String?, messages: [Message]) -> String {
        struct RequestDump: Encodable {
            let model: String
            let instructions: String?
            let input: [LLMRequestMessage]
        }

        let dump = RequestDump(
            model: modelName,
            instructions: instructions,
            input: LLMRequestSerializer.messages(from: messages)
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        guard let data = try? encoder.encode(dump),
              let text = String(data: data, encoding: .utf8) else {
            return "<failed to render request input>"
        }

        return text
    }

    private func metricsForBlockedOverflow(
        userMessageTokens: Int,
        historyTokens: Int,
        systemTokens: Int?,
        plannedInputTokens: Int,
        modelName: String,
        mode: TokenCountMode,
        timestamp: Date,
        description: String
    ) -> TurnMetrics {
        let costs = ModelCatalog.cost(inputTokens: plannedInputTokens, outputTokens: 0, modelName: modelName)

        return TurnMetrics(
            userMessageTokens: userMessageTokens,
            historyTokens: historyTokens,
            systemTokens: systemTokens,
            plannedInputTokens: plannedInputTokens,
            requestInputTokens: plannedInputTokens,
            responseOutputTokens: 0,
            totalTokens: plannedInputTokens,
            costInput: costs?.input,
            costOutput: costs?.output,
            costTotal: costs?.total,
            modelName: modelName,
            tokenCountMode: mode.rawValue,
            isLocalEstimate: mode == .localEstimate,
            timestamp: timestamp,
            latencyMs: 0,
            overflowPlanned: true,
            overflowError: false,
            errorDescription: description
        )
    }

    private func isOverflowError(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return lowered.contains("context") || lowered.contains("maximum context") || lowered.contains("token")
    }

    private func printLog(for turn: TurnRecord) {
        state.turnNumber += 1

        let metrics = turn.metrics

        let entry = AgentLogEntry(
            turnNumber: state.turnNumber,
            metrics: metrics,
            systemInstructionTokens: metrics.systemTokens,
            generationBackend: lastGenerationRuntimeForLogging?.backend.rawValue,
            provider: lastGenerationRuntimeForLogging?.providerKind.rawValue,
            endpoint: lastGenerationRuntimeForLogging?.endpointDescription
        )

        if AppSettings.verboseLogging() {
            print(AgentLogFormatter.verboseBlock(entry))
        } else {
            print(AgentLogFormatter.shortLine(entry))
        }
    }

    private func preflightSystemTokens(
        using counter: any TokenCounter,
        modelName: String,
        systemMessages: [Message],
        instructions: String?,
        userTokens: Int,
        historyTokens: Int,
        plannedInputTokens: Int
    ) async -> Int? {
        let trimmedInstructions = instructions?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if systemMessages.isEmpty && trimmedInstructions.isEmpty {
            return 0
        }

        if systemMessages.isEmpty && !trimmedInstructions.isEmpty {
            logSystemTokenWarning("system token split is unknown: only top-level instructions are present.")
            return nil
        }

        let systemInput = TokenCountRequestInput(
            input: .conversation(systemMessages),
            instructions: trimmedInstructions.isEmpty ? nil : trimmedInstructions
        )

        do {
            let counted = try await counter.countTokens(model: modelName, input: systemInput)
            guard counted >= 0 else {
                logSystemTokenWarning("system token split is negative (\(counted)).")
                return nil
            }

            let sum = userTokens + historyTokens + counted
            guard sum == plannedInputTokens else {
                logSystemTokenWarning("token split mismatch: planned=\(plannedInputTokens), sum=\(sum). system is marked unknown.")
                return nil
            }

            return counted
        } catch {
            logSystemTokenWarning("system token split failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func logSystemTokenWarning(_ text: String) {
        #if DEBUG
//        print("⚠️ Agent assertion warning: \(text)")
        #endif
//        print("⚠️ Agent warning: \(text)")
    }

    private struct RAGRewriteResolution {
        let rewriteMode: ChatRAGRewriteMode
        let rewriteSource: ChatRAGRewriteSource
        let retrievalQuery: String
        let rewrittenQuery: String?
        let serverRewriteEnabled: Bool
        let rewriteFailed: Bool
        let rewriteErrorDescription: String?
    }

    private func retrieveKnowledgeBaseContext(
        for query: String,
        generationRuntime: GenerationRuntime
    ) async -> RAGContextPayload {
        guard chat.isRAGEnabled else {
            return RAGContextPayload(context: nil, debugSnapshot: nil, response: nil, retrievalLatencyMs: 0)
        }

        let rewriteResolution = await resolveRAGRewrite(
            originalQuery: query,
            generationRuntime: generationRuntime
        )
        let request = RAGSearchRequest(
            query: rewriteResolution.retrievalQuery,
            topK: AppSettings.ragDefaultTopK(),
            strategy: AppSettings.ragDefaultStrategy(),
            useQueryRewrite: rewriteResolution.serverRewriteEnabled,
            useRelevanceFilter: chat.ragSettings.useRelevanceFilter,
            topKBeforeFilter: AppSettings.ragTopKBeforeFilter(),
            topKAfterFilter: AppSettings.ragTopKAfterFilter(),
            similarityThreshold: AppSettings.ragSimilarityThreshold()
        )

        verboseLog(
            """
            🧠 rag_search_start original="\(summarizeForLog(query))" retrieval="\(summarizeForLog(rewriteResolution.retrievalQuery))" \
            rewrite_mode=\(rewriteResolution.rewriteMode.rawValue) rewrite_source=\(rewriteResolution.rewriteSource.rawValue) \
            server_rewrite=\(rewriteResolution.serverRewriteEnabled) filter=\(chat.ragSettings.useRelevanceFilter) \
            topK=\(request.topK) before=\(request.topKBeforeFilter.map(String.init) ?? "nil") after=\(request.topKAfterFilter.map(String.init) ?? "nil") \
            threshold=\(request.similarityThreshold.map { String(format: "%.2f", $0) } ?? "nil")
            """
        )

        let retrievalStarted = DispatchTime.now().uptimeNanoseconds
        do {
            let response = try await ragService.search(request: request)
            let retrievalLatencyMs = Int((DispatchTime.now().uptimeNanoseconds - retrievalStarted) / 1_000_000)
            let grounded = await RAGGroundedAnswerService(client: generationRuntime.client).synthesize(
                query: query,
                response: response,
                apiKey: generationRuntime.apiKey
            )

            let formatted = RAGContextFormatter.format(
                results: response.results,
                maxResults: AppSettings.ragDefaultTopK()
            )
            let snapshot = ChatRAGDebugSnapshot(
                originalQuery: query,
                retrievalQuery: effectiveRetrievalQuery(
                    response: response,
                    resolution: rewriteResolution,
                    originalQuery: query
                ),
                rewriteMode: rewriteResolution.rewriteMode,
                rewrittenQuery: effectiveRewrittenQuery(
                    response: response,
                    resolution: rewriteResolution
                ),
                rewriteSource: effectiveRewriteSource(resolution: rewriteResolution),
                rewriteFailed: rewriteResolution.rewriteFailed,
                rewriteErrorDescription: rewriteResolution.rewriteErrorDescription,
                retrieval: response.retrieval,
                resultCount: response.results.count,
                results: response.results,
                answer: grounded.answer,
                sources: grounded.sources,
                quotes: grounded.quotes,
                isInsufficientContext: response.isInsufficientContext,
                groundingValidationIssues: grounded.validationIssues,
                generationBackend: generationRuntime.backend,
                generationModel: generationRuntime.modelName
            )
            if let formatted {
                let previewTitles = response.results.prefix(3).map { summarizeForLog($0.title.isEmpty ? $0.section : $0.title) }
                verboseLog(
                    "🧠 rag_results=\(response.results.count) formatted_chars=\(formatted.count) rewritten=\"\(summarizeForLog(snapshot.rewrittenQuery ?? ""))\" titles=\(previewTitles)"
                )
            } else {
                verboseLog("🧠 rag_results=0")
            }
            if rewriteResolution.rewriteFailed {
                verboseLog("🧠 rag_rewrite_fallback error=\(rewriteResolution.rewriteErrorDescription ?? "unknown")")
            }
            if let retrieval = response.retrieval {
                verboseLog(
                    "🧠 rag_pipeline rewrite=\(retrieval.rewriteEnabled.map(String.init(describing:)) ?? "nil") filter=\(retrieval.filterEnabled.map(String.init(describing:)) ?? "nil") before_count=\(retrieval.retrievedCountBeforeFilter.map(String.init) ?? "nil") after_count=\(retrieval.retrievedCountAfterFilter.map(String.init) ?? "nil")"
                )
            }
            if grounded.fallbackReason != nil {
                verboseLog("🧠 rag_grounding_fallback reason=\(grounded.fallbackReason ?? "unknown")")
            }
            if !grounded.validationIssues.isEmpty {
                verboseLog("🧠 rag_grounding_invalid issues=\(grounded.validationIssues.joined(separator: " | "))")
            }
            return RAGContextPayload(
                context: formatted,
                debugSnapshot: snapshot,
                response: response,
                retrievalLatencyMs: retrievalLatencyMs
            )
        } catch {
            verboseLog("🧠 rag_search_failed=\(error.localizedDescription)")
            let snapshot = ChatRAGDebugSnapshot(
                originalQuery: query,
                retrievalQuery: rewriteResolution.retrievalQuery,
                rewriteMode: rewriteResolution.rewriteMode,
                rewrittenQuery: rewriteResolution.rewrittenQuery,
                rewriteSource: rewriteResolution.rewriteSource,
                rewriteFailed: rewriteResolution.rewriteFailed,
                rewriteErrorDescription: rewriteResolution.rewriteErrorDescription,
                retrieval: nil,
                resultCount: 0,
                results: [],
                generationBackend: generationRuntime.backend,
                generationModel: generationRuntime.modelName
            )
            let retrievalLatencyMs = Int((DispatchTime.now().uptimeNanoseconds - retrievalStarted) / 1_000_000)
            return RAGContextPayload(
                context: nil,
                debugSnapshot: snapshot,
                response: nil,
                retrievalLatencyMs: retrievalLatencyMs
            )
        }
    }

    private func resolveRAGRewrite(
        originalQuery: String,
        generationRuntime: GenerationRuntime
    ) async -> RAGRewriteResolution {
        switch chat.ragSettings.rewriteMode {
        case .off:
            return RAGRewriteResolution(
                rewriteMode: .off,
                rewriteSource: .none,
                retrievalQuery: originalQuery,
                rewrittenQuery: nil,
                serverRewriteEnabled: false,
                rewriteFailed: false,
                rewriteErrorDescription: nil
            )
        case .server:
            return RAGRewriteResolution(
                rewriteMode: .server,
                rewriteSource: .server,
                retrievalQuery: originalQuery,
                rewrittenQuery: nil,
                serverRewriteEnabled: true,
                rewriteFailed: false,
                rewriteErrorDescription: nil
            )
        case .clientLLM:
            verboseLog("🧠 rag_rewrite_start mode=client_llm original=\"\(summarizeForLog(originalQuery))\"")
            do {
                let rewrittenQuery = try await RAGQueryRewriteService(client: generationRuntime.client).rewrite(
                    query: originalQuery,
                    apiKey: generationRuntime.apiKey ?? "",
                    model: generationRuntime.modelName
                )
                verboseLog("🧠 rag_rewrite_success rewritten=\"\(summarizeForLog(rewrittenQuery))\"")
                return RAGRewriteResolution(
                    rewriteMode: .clientLLM,
                    rewriteSource: .clientLLM,
                    retrievalQuery: rewrittenQuery,
                    rewrittenQuery: rewrittenQuery,
                    serverRewriteEnabled: false,
                    rewriteFailed: false,
                    rewriteErrorDescription: nil
                )
            } catch {
                verboseLog("🧠 rag_rewrite_failed error=\(error.localizedDescription)")
                return RAGRewriteResolution(
                    rewriteMode: .clientLLM,
                    rewriteSource: .none,
                    retrievalQuery: originalQuery,
                    rewrittenQuery: nil,
                    serverRewriteEnabled: false,
                    rewriteFailed: true,
                    rewriteErrorDescription: error.localizedDescription
                )
            }
        }
    }

    private func effectiveRewrittenQuery(
        response: RAGSearchResponse,
        resolution: RAGRewriteResolution
    ) -> String? {
        switch resolution.rewriteMode {
        case .off:
            return nil
        case .server:
            return response.rewrittenQuery
        case .clientLLM:
            return resolution.rewrittenQuery
        }
    }

    private func effectiveRetrievalQuery(
        response: RAGSearchResponse,
        resolution: RAGRewriteResolution,
        originalQuery: String
    ) -> String {
        switch resolution.rewriteMode {
        case .off:
            return originalQuery
        case .server:
            return response.rewrittenQuery ?? originalQuery
        case .clientLLM:
            return resolution.retrievalQuery
        }
    }

    private func effectiveRewriteSource(
        resolution: RAGRewriteResolution
    ) -> ChatRAGRewriteSource {
        switch resolution.rewriteMode {
        case .off:
            return .none
        case .server:
            return .server
        case .clientLLM:
            return resolution.rewrittenQuery == nil ? .none : .clientLLM
        }
    }

    private func syncChatStateFromStore() {
        guard let latest = try? store.loadChat(id: chat.id) else { return }
        chat = migrateLegacyRAGBackendIfNeeded(latest)
    }

    private func logGenerationRoute(
        scope: String,
        runtime: GenerationRuntime,
        extra: String? = nil
    ) {
        let suffix = extra.map { " \($0)" } ?? ""
        verboseLog(
            "🧠 generation_route scope=\(scope) backend=\(runtime.backend.rawValue) provider=\(runtime.providerKind.rawValue) service=\(runtime.serviceName) model=\(runtime.modelName) endpoint=\(runtime.endpointDescription)\(suffix)"
        )
    }

    private func validateGenerationRuntime(_ runtime: GenerationRuntime) throws {
        guard runtime.providerKind == .localHTTP else { return }
        guard runtime.endpointDescription != "<invalid local endpoint>" else {
            throw OpenAIClientError.apiError("Local LLM endpoint is invalid. Check the Custom HTTP base URL in Settings.")
        }
    }

    private func migrateLegacyRAGBackendIfNeeded(_ loadedChat: Chat) -> Chat {
        guard loadedChat.isRAGEnabled else { return loadedChat }
        guard loadedChat.ragSettings.generationBackend == .cloud else { return loadedChat }
        guard AppSettings.llmProviderKind() == .localHTTP else { return loadedChat }
        let hasRAGHistory = loadedChat.lastRAGDebugSnapshot != nil || !loadedChat.ragComparisonRuns.isEmpty
        guard !hasRAGHistory else {
            verboseLog("🧠 rag_backend_preserved chat_backend=cloud reason=existing_rag_history global_provider=localHTTP")
            return loadedChat
        }

        var migrated = loadedChat
        migrated.ragSettings = ChatRAGSettings(
            rewriteMode: loadedChat.ragSettings.rewriteMode,
            useRelevanceFilter: loadedChat.ragSettings.useRelevanceFilter,
            generationBackend: .local
        )
        migrated.updatedAt = Date()
        try? store.save(chat: migrated)
        verboseLog("🧠 rag_backend_migrated from=cloud to=local reason=global_provider_localHTTP")
        return migrated
    }

    private func verboseLog(_ text: String) {
        guard AppSettings.verboseLogging() else { return }
        print(text)
    }

    private func jsonEscapedString(_ value: String) -> String {
        let data = try? JSONEncoder().encode(value)
        return String(data: data ?? Data("null".utf8), encoding: .utf8) ?? "\"\""
    }

    private func summarizeForLog(_ text: String, limit: Int = 120) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let index = trimmed.index(trimmed.startIndex, offsetBy: limit)
        return String(trimmed[..<index]) + "..."
    }

    private static func benchmarkScenario12Messages() -> [String] {
        [
            "Мы собираем ТЗ для мобильного приложения. Нужен MVP для iOS.",
            "Целевая аудитория: менеджеры проектов и команды разработки.",
            "Главная функция: вести задачи по этапам и статусам.",
            "Добавь ограничение: оффлайн-режим обязателен.",
            "Плюс нужны роли пользователей: админ, редактор, наблюдатель.",
            "Техническое требование: авторизация через SSO.",
            "Сроки: beta через 6 недель.",
            "Бюджет ограничен, проси компромиссы по вторичным функциям.",
            "Нужны push-уведомления о дедлайнах.",
            "Сформируй draft ТЗ с разделами: цели, ограничения, фичи, риски.",
            "Добавь acceptance criteria в виде списка.",
            "Сделай финальную версию ТЗ кратко и структурировано."
        ]
    }
}

private struct AgentState {
    var turnNumber: Int = 0
    var planApproved: Bool = false
    var finishApproved: Bool = false
}

private struct ToolLoopOutcome {
    let response: LLMResponse
    var trace: AgentRunTrace
}

private struct FallbackTokenCounter: TokenCounter {
    let primary: any TokenCounter
    let fallback: RemoteTokenCounter
    let mode: TokenCountMode

    func countTokens(model: String, input: Any) async throws -> Int {
        do {
            return try await primary.countTokens(model: model, input: input)
        } catch {
            if mode == .localEstimate {
                return try await fallback.countTokens(model: model, input: input)
            }
            throw error
        }
    }
}
