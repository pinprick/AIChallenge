import Foundation

enum ChatRAGRewriteMode: String, Codable, CaseIterable, Identifiable {
    case off
    case server
    case clientLLM = "client_llm"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off:
            return "Off"
        case .server:
            return "Server"
        case .clientLLM:
            return "Client LLM"
        }
    }
}

enum ChatRAGRewriteSource: String, Codable, CaseIterable, Identifiable {
    case none
    case server
    case clientLLM = "client_llm"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none:
            return "None"
        case .server:
            return "Server"
        case .clientLLM:
            return "Client LLM"
        }
    }
}

enum RAGGenerationBackend: String, Codable, CaseIterable, Identifiable {
    case cloud
    case local

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cloud:
            return "Cloud Generation"
        case .local:
            return "Local Generation"
        }
    }

    var shortTitle: String {
        switch self {
        case .cloud:
            return "Cloud Gen"
        case .local:
            return "Fully Local"
        }
    }

    var providerKind: LLMProviderKind {
        switch self {
        case .cloud:
            return .openAI
        case .local:
            return .localHTTP
        }
    }
}

struct RAGComparisonAttempt: Codable, Identifiable {
    let id: UUID
    let backend: RAGGenerationBackend
    let model: String
    let answer: String?
    let generationLatencyMs: Int
    let pipelineLatencyMs: Int
    let inputTokens: Int
    let outputTokens: Int
    let totalTokens: Int
    let succeeded: Bool
    let errorSummary: String?
    let emptyResponse: Bool

    init(
        id: UUID = UUID(),
        backend: RAGGenerationBackend,
        model: String,
        answer: String?,
        generationLatencyMs: Int,
        pipelineLatencyMs: Int,
        inputTokens: Int,
        outputTokens: Int,
        totalTokens: Int,
        succeeded: Bool,
        errorSummary: String? = nil,
        emptyResponse: Bool = false
    ) {
        self.id = id
        self.backend = backend
        self.model = model
        self.answer = answer
        self.generationLatencyMs = generationLatencyMs
        self.pipelineLatencyMs = pipelineLatencyMs
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.succeeded = succeeded
        self.errorSummary = errorSummary
        self.emptyResponse = emptyResponse
    }
}

struct RAGComparisonRun: Codable, Identifiable {
    let id: UUID
    let chatId: UUID
    let query: String
    let retrievalQuery: String?
    let rewrittenQuery: String?
    let generationContext: String?
    let retrievalLatencyMs: Int
    let retrievalResultCount: Int
    let attempts: [RAGComparisonAttempt]
    let createdAt: Date
    var preferredBackend: RAGGenerationBackend?
    var notes: String?

    init(
        id: UUID = UUID(),
        chatId: UUID,
        query: String,
        retrievalQuery: String?,
        rewrittenQuery: String?,
        generationContext: String?,
        retrievalLatencyMs: Int,
        retrievalResultCount: Int,
        attempts: [RAGComparisonAttempt],
        createdAt: Date = Date(),
        preferredBackend: RAGGenerationBackend? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.chatId = chatId
        self.query = query
        self.retrievalQuery = retrievalQuery
        self.rewrittenQuery = rewrittenQuery
        self.generationContext = generationContext
        self.retrievalLatencyMs = retrievalLatencyMs
        self.retrievalResultCount = retrievalResultCount
        self.attempts = attempts
        self.createdAt = createdAt
        self.preferredBackend = preferredBackend
        self.notes = notes
    }
}

struct ChatRAGSettings: Codable {
    var rewriteMode: ChatRAGRewriteMode
    var useRelevanceFilter: Bool
    var generationBackend: RAGGenerationBackend

    init(
        rewriteMode: ChatRAGRewriteMode = .off,
        useRelevanceFilter: Bool = false,
        generationBackend: RAGGenerationBackend = .cloud
    ) {
        self.rewriteMode = rewriteMode
        self.useRelevanceFilter = useRelevanceFilter
        self.generationBackend = generationBackend
    }

    var useQueryRewrite: Bool {
        rewriteMode != .off
    }

    private enum CodingKeys: String, CodingKey {
        case rewriteMode
        case useQueryRewrite
        case useRelevanceFilter
        case generationBackend
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let rewriteMode = try container.decodeIfPresent(ChatRAGRewriteMode.self, forKey: .rewriteMode) {
            self.rewriteMode = rewriteMode
        } else {
            let legacyUseQueryRewrite = try container.decodeIfPresent(Bool.self, forKey: .useQueryRewrite) ?? false
            self.rewriteMode = legacyUseQueryRewrite ? .server : .off
        }
        self.useRelevanceFilter = try container.decodeIfPresent(Bool.self, forKey: .useRelevanceFilter) ?? false
        self.generationBackend = try container.decodeIfPresent(RAGGenerationBackend.self, forKey: .generationBackend) ?? .cloud
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rewriteMode, forKey: .rewriteMode)
        try container.encode(useRelevanceFilter, forKey: .useRelevanceFilter)
        try container.encode(generationBackend, forKey: .generationBackend)
    }
}

struct ChatRAGDebugSnapshot: Codable {
    var originalQuery: String?
    var retrievalQuery: String?
    var rewriteMode: ChatRAGRewriteMode
    var rewrittenQuery: String?
    var rewriteSource: ChatRAGRewriteSource
    var rewriteFailed: Bool
    var rewriteErrorDescription: String?
    var retrieval: RetrievalDebugInfo?
    var resultCount: Int
    var results: [RAGSearchResult]
    var answer: String?
    var sources: [RAGGroundedSource]
    var quotes: [RAGGroundedQuote]
    var isInsufficientContext: Bool
    var groundingValidationIssues: [String]
    var generationBackend: RAGGenerationBackend?
    var generationModel: String?

    init(
        originalQuery: String? = nil,
        retrievalQuery: String? = nil,
        rewriteMode: ChatRAGRewriteMode = .off,
        rewrittenQuery: String? = nil,
        rewriteSource: ChatRAGRewriteSource = .none,
        rewriteFailed: Bool = false,
        rewriteErrorDescription: String? = nil,
        retrieval: RetrievalDebugInfo? = nil,
        resultCount: Int = 0,
        results: [RAGSearchResult] = [],
        answer: String? = nil,
        sources: [RAGGroundedSource] = [],
        quotes: [RAGGroundedQuote] = [],
        isInsufficientContext: Bool = false,
        groundingValidationIssues: [String] = [],
        generationBackend: RAGGenerationBackend? = nil,
        generationModel: String? = nil
    ) {
        self.originalQuery = originalQuery
        self.retrievalQuery = retrievalQuery
        self.rewriteMode = rewriteMode
        self.rewrittenQuery = rewrittenQuery
        self.rewriteSource = rewriteSource
        self.rewriteFailed = rewriteFailed
        self.rewriteErrorDescription = rewriteErrorDescription
        self.retrieval = retrieval
        self.resultCount = resultCount
        self.results = results
        self.answer = answer
        self.sources = sources
        self.quotes = quotes
        self.isInsufficientContext = isInsufficientContext
        self.groundingValidationIssues = groundingValidationIssues
        self.generationBackend = generationBackend
        self.generationModel = generationModel
    }

    private enum CodingKeys: String, CodingKey {
        case originalQuery
        case retrievalQuery
        case rewriteMode
        case rewrittenQuery
        case rewriteSource
        case rewriteFailed
        case rewriteErrorDescription
        case retrieval
        case resultCount
        case results
        case answer
        case sources
        case quotes
        case isInsufficientContext
        case groundingValidationIssues
        case generationBackend
        case generationModel
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        originalQuery = try container.decodeIfPresent(String.self, forKey: .originalQuery)
        retrievalQuery = try container.decodeIfPresent(String.self, forKey: .retrievalQuery)
        rewriteMode = try container.decodeIfPresent(ChatRAGRewriteMode.self, forKey: .rewriteMode) ?? .off
        rewrittenQuery = try container.decodeIfPresent(String.self, forKey: .rewrittenQuery)
        rewriteSource = try container.decodeIfPresent(ChatRAGRewriteSource.self, forKey: .rewriteSource) ?? .none
        rewriteFailed = try container.decodeIfPresent(Bool.self, forKey: .rewriteFailed) ?? false
        rewriteErrorDescription = try container.decodeIfPresent(String.self, forKey: .rewriteErrorDescription)
        retrieval = try container.decodeIfPresent(RetrievalDebugInfo.self, forKey: .retrieval)
        resultCount = try container.decodeIfPresent(Int.self, forKey: .resultCount) ?? 0
        results = try container.decodeIfPresent([RAGSearchResult].self, forKey: .results) ?? []
        answer = try container.decodeIfPresent(String.self, forKey: .answer)
        sources = try container.decodeIfPresent([RAGGroundedSource].self, forKey: .sources) ?? []
        quotes = try container.decodeIfPresent([RAGGroundedQuote].self, forKey: .quotes) ?? []
        isInsufficientContext = try container.decodeIfPresent(Bool.self, forKey: .isInsufficientContext) ?? false
        groundingValidationIssues = try container.decodeIfPresent([String].self, forKey: .groundingValidationIssues) ?? []
        generationBackend = try container.decodeIfPresent(RAGGenerationBackend.self, forKey: .generationBackend)
        generationModel = try container.decodeIfPresent(String.self, forKey: .generationModel)
    }
}

struct Chat: Codable, Identifiable {
    let id: UUID
    var title: String
    var messages: [Message]
    var turns: [TurnRecord]
    var summaryBlocks: [SummaryBlock]
    var benchmarkEntries: [BenchmarkEntry]
    var agentRunTraces: [AgentRunTrace]
    var taskContext: TaskContext?
    var taskArtifacts: [TaskArtifact]
    var lastRawJSONResponse: String?
    var lastCodeReviewResult: CodeReviewResult?
    var lastFileAssistantResult: FileAssistantResult?
    var planArtifact: PlanArtifact?
    var executionArtifact: ExecutionArtifact?
    var validationArtifact: ValidationArtifact?
    var lastScheduleResponse: ScheduleLLMResponse?
    var scheduledTaskBindings: [ScheduledTaskBinding]
    var pendingAckResultIDs: [String]
    var deliveredResultIDs: [String]
    var invariantsOverride: [AnyInvariant]?
    var invariantViolations: [InvariantViolation]
    var projectId: UUID?
    var workingMemoryModeOverride: WorkingMemoryMode?
    var longTermMemoryModeOverride: LongTermMemoryMode?
    var factsMemory: FactsMemory?
    var branchState: BranchConversationState?
    var systemInstructions: String
    var isRAGEnabled: Bool
    var ragSettings: ChatRAGSettings
    var lastRAGContext: String?
    var lastRAGDebugSnapshot: ChatRAGDebugSnapshot?
    var ragComparisonRuns: [RAGComparisonRun]
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "New Chat",
        messages: [Message] = [],
        turns: [TurnRecord] = [],
        summaryBlocks: [SummaryBlock] = [],
        benchmarkEntries: [BenchmarkEntry] = [],
        agentRunTraces: [AgentRunTrace] = [],
        taskContext: TaskContext? = nil,
        taskArtifacts: [TaskArtifact] = [],
        lastRawJSONResponse: String? = nil,
        lastCodeReviewResult: CodeReviewResult? = nil,
        lastFileAssistantResult: FileAssistantResult? = nil,
        planArtifact: PlanArtifact? = nil,
        executionArtifact: ExecutionArtifact? = nil,
        validationArtifact: ValidationArtifact? = nil,
        lastScheduleResponse: ScheduleLLMResponse? = nil,
        scheduledTaskBindings: [ScheduledTaskBinding] = [],
        pendingAckResultIDs: [String] = [],
        deliveredResultIDs: [String] = [],
        invariantsOverride: [AnyInvariant]? = nil,
        invariantViolations: [InvariantViolation] = [],
        projectId: UUID? = nil,
        workingMemoryModeOverride: WorkingMemoryMode? = nil,
        longTermMemoryModeOverride: LongTermMemoryMode? = nil,
        factsMemory: FactsMemory? = nil,
        branchState: BranchConversationState? = nil,
        systemInstructions: String = "",
        isRAGEnabled: Bool = false,
        ragSettings: ChatRAGSettings = ChatRAGSettings(),
        lastRAGContext: String? = nil,
        lastRAGDebugSnapshot: ChatRAGDebugSnapshot? = nil,
        ragComparisonRuns: [RAGComparisonRun] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.turns = turns
        self.summaryBlocks = summaryBlocks
        self.benchmarkEntries = benchmarkEntries
        self.agentRunTraces = agentRunTraces
        self.taskContext = taskContext
        self.taskArtifacts = taskArtifacts
        self.lastRawJSONResponse = lastRawJSONResponse
        self.lastCodeReviewResult = lastCodeReviewResult
        self.lastFileAssistantResult = lastFileAssistantResult
        self.planArtifact = planArtifact
        self.executionArtifact = executionArtifact
        self.validationArtifact = validationArtifact
        self.lastScheduleResponse = lastScheduleResponse
        self.scheduledTaskBindings = scheduledTaskBindings
        self.pendingAckResultIDs = pendingAckResultIDs
        self.deliveredResultIDs = deliveredResultIDs
        self.invariantsOverride = invariantsOverride
        self.invariantViolations = invariantViolations
        self.projectId = projectId
        self.workingMemoryModeOverride = workingMemoryModeOverride
        self.longTermMemoryModeOverride = longTermMemoryModeOverride
        self.factsMemory = factsMemory
        self.branchState = branchState
        self.systemInstructions = systemInstructions
        self.isRAGEnabled = isRAGEnabled
        self.ragSettings = ragSettings
        self.lastRAGContext = lastRAGContext
        self.lastRAGDebugSnapshot = lastRAGDebugSnapshot
        self.ragComparisonRuns = ragComparisonRuns
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case messages
        case turns
        case summaryBlocks
        case benchmarkEntries
        case agentRunTraces
        case taskContext
        case taskArtifacts
        case lastRawJSONResponse
        case lastCodeReviewResult
        case lastFileAssistantResult
        case planArtifact
        case executionArtifact
        case validationArtifact
        case lastScheduleResponse
        case scheduledTaskBindings
        case pendingAckResultIDs
        case deliveredResultIDs
        case invariantsOverride
        case invariantViolations
        case projectId
        case workingMemoryModeOverride
        case longTermMemoryModeOverride
        case factsMemory
        case branchState
        case systemInstructions
        case isRAGEnabled
        case ragSettings
        case lastRAGContext
        case lastRAGDebugSnapshot
        case ragComparisonRuns
        case createdAt
        case updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        messages = try container.decode([Message].self, forKey: .messages)
        turns = try container.decodeIfPresent([TurnRecord].self, forKey: .turns) ?? []
        summaryBlocks = try container.decodeIfPresent([SummaryBlock].self, forKey: .summaryBlocks) ?? []
        benchmarkEntries = try container.decodeIfPresent([BenchmarkEntry].self, forKey: .benchmarkEntries) ?? []
        agentRunTraces = try container.decodeIfPresent([AgentRunTrace].self, forKey: .agentRunTraces) ?? []
        taskContext = try container.decodeIfPresent(TaskContext.self, forKey: .taskContext)
        taskArtifacts = try container.decodeIfPresent([TaskArtifact].self, forKey: .taskArtifacts) ?? []
        lastRawJSONResponse = try container.decodeIfPresent(String.self, forKey: .lastRawJSONResponse)
        lastCodeReviewResult = try container.decodeIfPresent(CodeReviewResult.self, forKey: .lastCodeReviewResult)
        lastFileAssistantResult = try container.decodeIfPresent(FileAssistantResult.self, forKey: .lastFileAssistantResult)
        planArtifact = try container.decodeIfPresent(PlanArtifact.self, forKey: .planArtifact)
        executionArtifact = try container.decodeIfPresent(ExecutionArtifact.self, forKey: .executionArtifact)
        validationArtifact = try container.decodeIfPresent(ValidationArtifact.self, forKey: .validationArtifact)
        lastScheduleResponse = try container.decodeIfPresent(ScheduleLLMResponse.self, forKey: .lastScheduleResponse)
        scheduledTaskBindings = try container.decodeIfPresent([ScheduledTaskBinding].self, forKey: .scheduledTaskBindings) ?? []
        pendingAckResultIDs = try container.decodeIfPresent([String].self, forKey: .pendingAckResultIDs) ?? []
        deliveredResultIDs = try container.decodeIfPresent([String].self, forKey: .deliveredResultIDs) ?? []
        invariantsOverride = try container.decodeIfPresent([AnyInvariant].self, forKey: .invariantsOverride)
        invariantViolations = try container.decodeIfPresent([InvariantViolation].self, forKey: .invariantViolations) ?? []
        projectId = try container.decodeIfPresent(UUID.self, forKey: .projectId)
        workingMemoryModeOverride = try container.decodeIfPresent(WorkingMemoryMode.self, forKey: .workingMemoryModeOverride)
        longTermMemoryModeOverride = try container.decodeIfPresent(LongTermMemoryMode.self, forKey: .longTermMemoryModeOverride)
        factsMemory = try container.decodeIfPresent(FactsMemory.self, forKey: .factsMemory)
        branchState = try container.decodeIfPresent(BranchConversationState.self, forKey: .branchState)
        systemInstructions = try container.decode(String.self, forKey: .systemInstructions)
        isRAGEnabled = try container.decodeIfPresent(Bool.self, forKey: .isRAGEnabled) ?? false
        ragSettings = try container.decodeIfPresent(ChatRAGSettings.self, forKey: .ragSettings) ?? ChatRAGSettings()
        lastRAGContext = try container.decodeIfPresent(String.self, forKey: .lastRAGContext)
        lastRAGDebugSnapshot = try container.decodeIfPresent(ChatRAGDebugSnapshot.self, forKey: .lastRAGDebugSnapshot)
        ragComparisonRuns = try container.decodeIfPresent([RAGComparisonRun].self, forKey: .ragComparisonRuns) ?? []
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    mutating func appendArtifactsDeduplicated(_ incoming: [TaskArtifact]) {
        guard !incoming.isEmpty else { return }
        for artifact in incoming {
            let exists = taskArtifacts.contains {
                $0.type == artifact.type &&
                $0.title == artifact.title &&
                $0.content == artifact.content &&
                $0.stage == artifact.stage
            }
            if !exists {
                taskArtifacts.append(artifact)
            }
        }
    }

    mutating func upsertScheduledTaskBinding(_ binding: ScheduledTaskBinding) {
        if let index = scheduledTaskBindings.firstIndex(where: { $0.taskID == binding.taskID }) {
            scheduledTaskBindings[index] = binding
        } else {
            scheduledTaskBindings.append(binding)
        }
    }
}

struct ChatSummary: Codable, Identifiable {
    let id: UUID
    var title: String
    var projectId: UUID?
    let createdAt: Date
    var updatedAt: Date

    init(chat: Chat) {
        self.id = chat.id
        self.title = chat.title
        self.projectId = chat.projectId
        self.createdAt = chat.createdAt
        self.updatedAt = chat.updatedAt
    }
}
