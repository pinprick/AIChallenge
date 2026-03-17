import Foundation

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
    var lastRAGContext: String?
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
        lastRAGContext: String? = nil,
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
        self.lastRAGContext = lastRAGContext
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
        case lastRAGContext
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
        lastRAGContext = try container.decodeIfPresent(String.self, forKey: .lastRAGContext)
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
