import Foundation

struct Chat: Codable, Identifiable {
    let id: UUID
    var title: String
    var messages: [Message]
    var turns: [TurnRecord]
    var summaryBlocks: [SummaryBlock]
    var benchmarkEntries: [BenchmarkEntry]
    var projectId: UUID?
    var workingMemoryModeOverride: WorkingMemoryMode?
    var longTermMemoryModeOverride: LongTermMemoryMode?
    var factsMemory: FactsMemory?
    var branchState: BranchConversationState?
    var systemInstructions: String
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "New Chat",
        messages: [Message] = [],
        turns: [TurnRecord] = [],
        summaryBlocks: [SummaryBlock] = [],
        benchmarkEntries: [BenchmarkEntry] = [],
        projectId: UUID? = nil,
        workingMemoryModeOverride: WorkingMemoryMode? = nil,
        longTermMemoryModeOverride: LongTermMemoryMode? = nil,
        factsMemory: FactsMemory? = nil,
        branchState: BranchConversationState? = nil,
        systemInstructions: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.turns = turns
        self.summaryBlocks = summaryBlocks
        self.benchmarkEntries = benchmarkEntries
        self.projectId = projectId
        self.workingMemoryModeOverride = workingMemoryModeOverride
        self.longTermMemoryModeOverride = longTermMemoryModeOverride
        self.factsMemory = factsMemory
        self.branchState = branchState
        self.systemInstructions = systemInstructions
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
        case projectId
        case workingMemoryModeOverride
        case longTermMemoryModeOverride
        case factsMemory
        case branchState
        case systemInstructions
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
        projectId = try container.decodeIfPresent(UUID.self, forKey: .projectId)
        workingMemoryModeOverride = try container.decodeIfPresent(WorkingMemoryMode.self, forKey: .workingMemoryModeOverride)
        longTermMemoryModeOverride = try container.decodeIfPresent(LongTermMemoryMode.self, forKey: .longTermMemoryModeOverride)
        factsMemory = try container.decodeIfPresent(FactsMemory.self, forKey: .factsMemory)
        branchState = try container.decodeIfPresent(BranchConversationState.self, forKey: .branchState)
        systemInstructions = try container.decode(String.self, forKey: .systemInstructions)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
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
