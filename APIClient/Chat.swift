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

struct ChatRAGSettings: Codable {
    var rewriteMode: ChatRAGRewriteMode
    var useRelevanceFilter: Bool

    init(
        rewriteMode: ChatRAGRewriteMode = .off,
        useRelevanceFilter: Bool = false
    ) {
        self.rewriteMode = rewriteMode
        self.useRelevanceFilter = useRelevanceFilter
    }

    var useQueryRewrite: Bool {
        rewriteMode != .off
    }

    private enum CodingKeys: String, CodingKey {
        case rewriteMode
        case useQueryRewrite
        case useRelevanceFilter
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
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rewriteMode, forKey: .rewriteMode)
        try container.encode(useRelevanceFilter, forKey: .useRelevanceFilter)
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
        groundingValidationIssues: [String] = []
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
