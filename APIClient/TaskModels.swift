import Foundation

enum TaskStage: String, Codable, CaseIterable {
    case planning
    case execution
    case validation
    case done
}

enum TaskProfile: String, Codable, CaseIterable, Identifiable {
    case development
    case research
    case schedule
    case simple

    var id: String { rawValue }

    var title: String {
        switch self {
        case .development: return "Development"
        case .research: return "Research"
        case .schedule: return "Schedule"
        case .simple: return "Simple"
        }
    }
}

enum ConversationMode: String, Codable {
    case simpleChat
    case structuredTask

    var requestFormat: String {
        switch self {
        case .simpleChat:
            return "plain_text"
        case .structuredTask:
            return "structured_json"
        }
    }
}

extension TaskProfile {
    var conversationMode: ConversationMode {
        switch self {
        case .simple:
            return .simpleChat
        case .development, .research, .schedule:
            return .structuredTask
        }
    }
}

enum TaskProfileSelectionMode: String, Codable, CaseIterable, Identifiable {
    case auto
    case manual

    var id: String { rawValue }
}

struct TaskContext: Codable, Identifiable {
    let id: UUID
    var taskTitle: String
    var profile: TaskProfile
    var profileSelectionMode: TaskProfileSelectionMode
    var profileAutoDetected: TaskProfile?
    var profileManuallySelected: TaskProfile?
    var stage: TaskStage
    var stepIndex: Int
    var stepTotal: Int
    var plan: [String]
    var done: [String]
    var current: String
    var expectedAction: String
    var isPaused: Bool
    var pausedAt: Date?
    var lastUpdated: Date

    // Deterministic transition flags stored as data.
    var isPlanComplete: Bool
    var isReadyForValidation: Bool
    var validationDecision: String?

    init(
        id: UUID = UUID(),
        taskTitle: String = "Task",
        profile: TaskProfile = .simple,
        profileSelectionMode: TaskProfileSelectionMode = .auto,
        profileAutoDetected: TaskProfile? = .simple,
        profileManuallySelected: TaskProfile? = nil,
        stage: TaskStage = .planning,
        stepIndex: Int = 0,
        stepTotal: Int = 0,
        plan: [String] = [],
        done: [String] = [],
        current: String = "",
        expectedAction: String = "",
        isPaused: Bool = false,
        pausedAt: Date? = nil,
        lastUpdated: Date = Date(),
        isPlanComplete: Bool = false,
        isReadyForValidation: Bool = false,
        validationDecision: String? = nil
    ) {
        self.id = id
        self.taskTitle = taskTitle
        self.profile = profile
        self.profileSelectionMode = profileSelectionMode
        self.profileAutoDetected = profileAutoDetected
        self.profileManuallySelected = profileManuallySelected
        self.stage = stage
        self.stepIndex = stepIndex
        self.stepTotal = stepTotal
        self.plan = plan
        self.done = done
        self.current = current
        self.expectedAction = expectedAction
        self.isPaused = isPaused
        self.pausedAt = pausedAt
        self.lastUpdated = lastUpdated
        self.isPlanComplete = isPlanComplete
        self.isReadyForValidation = isReadyForValidation
        self.validationDecision = validationDecision
    }

    var effectiveProfile: TaskProfile {
        switch profileSelectionMode {
        case .auto:
            return profileAutoDetected ?? .simple
        case .manual:
            return profileManuallySelected ?? profile
        }
    }

    var conversationMode: ConversationMode {
        effectiveProfile.conversationMode
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case taskTitle
        case profile
        case profileSelectionMode
        case profileAutoDetected
        case profileManuallySelected
        case stage
        case stepIndex
        case stepTotal
        case plan
        case done
        case current
        case expectedAction
        case isPaused
        case pausedAt
        case lastUpdated
        case isPlanComplete
        case isReadyForValidation
        case validationDecision
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        taskTitle = try container.decodeIfPresent(String.self, forKey: .taskTitle) ?? "Task"
        profile = try container.decodeIfPresent(TaskProfile.self, forKey: .profile) ?? .simple
        profileSelectionMode = try container.decodeIfPresent(TaskProfileSelectionMode.self, forKey: .profileSelectionMode) ?? .auto
        profileAutoDetected = try container.decodeIfPresent(TaskProfile.self, forKey: .profileAutoDetected) ?? .simple
        profileManuallySelected = try container.decodeIfPresent(TaskProfile.self, forKey: .profileManuallySelected)
        stage = try container.decodeIfPresent(TaskStage.self, forKey: .stage) ?? .planning
        stepIndex = try container.decodeIfPresent(Int.self, forKey: .stepIndex) ?? 0
        stepTotal = try container.decodeIfPresent(Int.self, forKey: .stepTotal) ?? 0
        plan = try container.decodeIfPresent([String].self, forKey: .plan) ?? []
        done = try container.decodeIfPresent([String].self, forKey: .done) ?? []
        current = try container.decodeIfPresent(String.self, forKey: .current) ?? ""
        expectedAction = try container.decodeIfPresent(String.self, forKey: .expectedAction) ?? ""
        isPaused = try container.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        pausedAt = try container.decodeIfPresent(Date.self, forKey: .pausedAt)
        lastUpdated = try container.decodeIfPresent(Date.self, forKey: .lastUpdated) ?? Date()
        isPlanComplete = try container.decodeIfPresent(Bool.self, forKey: .isPlanComplete) ?? false
        isReadyForValidation = try container.decodeIfPresent(Bool.self, forKey: .isReadyForValidation) ?? false
        validationDecision = try container.decodeIfPresent(String.self, forKey: .validationDecision)
    }
}

struct PlanArtifact: Codable {
    var goal: String
    var assumptions: [String]
    var constraints: [String]
    var steps: [String]
    var acceptanceCriteria: [String]
    var questions: [String]
    var risks: [String]

    init(
        goal: String = "",
        assumptions: [String] = [],
        constraints: [String] = [],
        steps: [String] = [],
        acceptanceCriteria: [String] = [],
        questions: [String] = [],
        risks: [String] = []
    ) {
        self.goal = goal
        self.assumptions = assumptions
        self.constraints = constraints
        self.steps = steps
        self.acceptanceCriteria = acceptanceCriteria
        self.questions = questions
        self.risks = risks
    }
}

struct ExecutionArtifact: Codable {
    var changesSummary: String
    var filesChanged: [String]
    var commandsToRun: [String]
    var notes: String
    var openIssues: [String]

    init(
        changesSummary: String = "",
        filesChanged: [String] = [],
        commandsToRun: [String] = [],
        notes: String = "",
        openIssues: [String] = []
    ) {
        self.changesSummary = changesSummary
        self.filesChanged = filesChanged
        self.commandsToRun = commandsToRun
        self.notes = notes
        self.openIssues = openIssues
    }
}

struct ValidationArtifact: Codable {
    var checklistResults: [String]
    var testsStatus: String
    var deviations: [String]
    var decision: String
    var fixesNeeded: [String]

    init(
        checklistResults: [String] = [],
        testsStatus: String = "",
        deviations: [String] = [],
        decision: String = "needsFixes",
        fixesNeeded: [String] = []
    ) {
        self.checklistResults = checklistResults
        self.testsStatus = testsStatus
        self.deviations = deviations
        self.decision = decision
        self.fixesNeeded = fixesNeeded
    }
}

enum ScheduleIntent: String, Codable {
    case createSchedule = "create_schedule"
    case notSchedule = "not_schedule"
}

enum ScheduleKind: String, Codable, CaseIterable {
    case weather
    case reminder
    case summary
    case generic
}

enum ScheduleParameterValueType: String, Codable, CaseIterable {
    case string
    case number
    case bool
    case json
}

struct ScheduleParameterEntry: Codable {
    let key: String
    let valueType: ScheduleParameterValueType
    let stringValue: String?
    let numberValue: Double?
    let boolValue: Bool?
    let jsonValue: String?

    init(key: String, value: RawJSONValue) {
        self.key = key
        switch value {
        case .string(let string):
            valueType = .string
            stringValue = string
            numberValue = nil
            boolValue = nil
            jsonValue = nil
        case .number(let number):
            valueType = .number
            stringValue = nil
            numberValue = number
            boolValue = nil
            jsonValue = nil
        case .bool(let bool):
            valueType = .bool
            stringValue = nil
            numberValue = nil
            boolValue = bool
            jsonValue = nil
        case .object, .array, .null:
            valueType = .json
            stringValue = nil
            numberValue = nil
            boolValue = nil
            jsonValue = value.prettyPrintedString() ?? "null"
        }
    }

    var rawValue: RawJSONValue {
        switch valueType {
        case .string:
            return .string(stringValue ?? "")
        case .number:
            return .number(numberValue ?? 0)
        case .bool:
            return .bool(boolValue ?? false)
        case .json:
            guard let jsonValue, let data = jsonValue.data(using: .utf8) else {
                return .null
            }
            return (try? JSONDecoder().decode(RawJSONValue.self, from: data)) ?? .string(jsonValue)
        }
    }
}

struct SchedulePayload: Codable {
    var kind: ScheduleKind
    var title: String
    var prompt: String
    var intervalMinutes: Int?
    var runAt: String?
    var parameters: [String: RawJSONValue]

    init(
        kind: ScheduleKind,
        title: String,
        prompt: String,
        intervalMinutes: Int? = nil,
        runAt: String? = nil,
        parameters: [String: RawJSONValue] = [:]
    ) {
        self.kind = kind
        self.title = title
        self.prompt = prompt
        self.intervalMinutes = intervalMinutes
        self.runAt = runAt
        self.parameters = parameters
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case title
        case prompt
        case intervalMinutes
        case runAt
        case parameters
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(ScheduleKind.self, forKey: .kind)
        title = try container.decode(String.self, forKey: .title)
        prompt = try container.decode(String.self, forKey: .prompt)
        intervalMinutes = try container.decodeIfPresent(Int.self, forKey: .intervalMinutes)
        runAt = try container.decodeIfPresent(String.self, forKey: .runAt)

        if let entries = try? container.decode([ScheduleParameterEntry].self, forKey: .parameters) {
            parameters = Dictionary(uniqueKeysWithValues: entries.map { ($0.key, $0.rawValue) })
        } else {
            parameters = try container.decodeIfPresent([String: RawJSONValue].self, forKey: .parameters) ?? [:]
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encode(prompt, forKey: .prompt)
        try container.encodeIfPresent(intervalMinutes, forKey: .intervalMinutes)
        try container.encodeIfPresent(runAt, forKey: .runAt)
        let entries = parameters.keys.sorted().map { key in
            ScheduleParameterEntry(key: key, value: parameters[key] ?? .null)
        }
        try container.encode(entries, forKey: .parameters)
    }
}

struct ScheduleLLMResponse: Codable {
    let intent: ScheduleIntent
    let assistantMessage: String
    let schedule: SchedulePayload?

    init(intent: ScheduleIntent, assistantMessage: String, schedule: SchedulePayload?) {
        self.intent = intent
        self.assistantMessage = assistantMessage
        self.schedule = schedule
    }

    private enum CodingKeys: String, CodingKey {
        case intent
        case assistantMessage
        case schedule
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        intent = try container.decode(ScheduleIntent.self, forKey: .intent)
        assistantMessage = try container.decode(String.self, forKey: .assistantMessage)
        schedule = try container.decodeIfPresent(SchedulePayload.self, forKey: .schedule)

        if intent == .createSchedule, schedule == nil {
            throw DecodingError.dataCorruptedError(
                forKey: .schedule,
                in: container,
                debugDescription: "schedule is required when intent=create_schedule"
            )
        }
    }
}

protocol Invariant: Codable {
    var id: String { get }
    var description: String { get }
    func check(responseText: String) -> Bool
}

struct MaxDepsInvariant: Invariant, Codable {
    let id: String
    let max: Int

    init(id: String = UUID().uuidString, max: Int) {
        self.id = id
        self.max = max
    }

    var description: String {
        "Do not suggest using more than \(max) external libraries."
    }

    func check(responseText: String) -> Bool {
        let words = responseText.lowercased().components(separatedBy: .whitespacesAndNewlines)
        let hitCount = words.filter { $0.contains("library") || $0.contains("dependency") || $0.contains("package") }.count
        return hitCount <= max
    }
}

struct NoBannedWordsInvariant: Invariant, Codable {
    let id: String
    let banned: [String]

    init(id: String = UUID().uuidString, banned: [String]) {
        self.id = id
        self.banned = banned
    }

    var description: String {
        "Forbidden words: \(banned.joined(separator: ", "))."
    }

    func check(responseText: String) -> Bool {
        let lowered = responseText.lowercased()
        return banned.allSatisfy { !lowered.contains($0.lowercased()) }
    }
}

struct StackOnlyInvariant: Invariant, Codable {
    let id: String
    let allowed: [String]

    init(id: String = UUID().uuidString, allowed: [String]) {
        self.id = id
        self.allowed = allowed
    }

    var description: String {
        "Only allowed stack keywords: \(allowed.joined(separator: ", "))."
    }

    func check(responseText: String) -> Bool {
        let known = ["react", "angular", "vue", "kotlin", "flutter", "django", "rails", "laravel", "spring", "nestjs"]
        let lowered = responseText.lowercased()
        let allowedLowercased = Set(allowed.map { $0.lowercased() })
        let disallowedMentioned = known.filter { keyword in
            lowered.contains(keyword) && !allowedLowercased.contains(keyword)
        }
        return disallowedMentioned.isEmpty
    }
}

struct GenericTextInvariant: Invariant, Codable {
    let id: String
    var name: String
    var description: String
    var forbiddenKeywords: [String]
    var requiredKeywords: [String]

    init(
        id: String = UUID().uuidString,
        name: String,
        description: String,
        forbiddenKeywords: [String],
        requiredKeywords: [String]
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.forbiddenKeywords = forbiddenKeywords
        self.requiredKeywords = requiredKeywords
    }

    func check(responseText: String) -> Bool {
        let lowered = responseText.lowercased()
        let forbiddenFound = forbiddenKeywords.contains { keyword in
            !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            lowered.contains(keyword.lowercased())
        }
        if forbiddenFound {
            return false
        }

        let missingRequired = requiredKeywords.contains { keyword in
            let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return false }
            return !lowered.contains(trimmed.lowercased())
        }
        return !missingRequired
    }
}

enum AnyInvariant: Codable, Identifiable {
    case maxDeps(MaxDepsInvariant)
    case noBannedWords(NoBannedWordsInvariant)
    case stackOnly(StackOnlyInvariant)
    case genericText(GenericTextInvariant)

    var id: String {
        switch self {
        case .maxDeps(let value): return value.id
        case .noBannedWords(let value): return value.id
        case .stackOnly(let value): return value.id
        case .genericText(let value): return value.id
        }
    }

    var description: String {
        switch self {
        case .maxDeps(let value): return value.description
        case .noBannedWords(let value): return value.description
        case .stackOnly(let value): return value.description
        case .genericText(let value):
            let forbidden = value.forbiddenKeywords.isEmpty ? nil : "forbidden: \(value.forbiddenKeywords.joined(separator: ", "))"
            let required = value.requiredKeywords.isEmpty ? nil : "required: \(value.requiredKeywords.joined(separator: ", "))"
            let details = [forbidden, required].compactMap { $0 }.joined(separator: "; ")
            return details.isEmpty ? "[\(value.name)] \(value.description)" : "[\(value.name)] \(value.description) (\(details))"
        }
    }

    func check(responseText: String) -> Bool {
        switch self {
        case .maxDeps(let value): return value.check(responseText: responseText)
        case .noBannedWords(let value): return value.check(responseText: responseText)
        case .stackOnly(let value): return value.check(responseText: responseText)
        case .genericText(let value): return value.check(responseText: responseText)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case payload
    }

    private enum Kind: String, Codable {
        case maxDeps
        case noBannedWords
        case stackOnly
        case genericText
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(Kind.self, forKey: .type)
        switch type {
        case .maxDeps:
            self = .maxDeps(try container.decode(MaxDepsInvariant.self, forKey: .payload))
        case .noBannedWords:
            self = .noBannedWords(try container.decode(NoBannedWordsInvariant.self, forKey: .payload))
        case .stackOnly:
            self = .stackOnly(try container.decode(StackOnlyInvariant.self, forKey: .payload))
        case .genericText:
            self = .genericText(try container.decode(GenericTextInvariant.self, forKey: .payload))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .maxDeps(let value):
            try container.encode(Kind.maxDeps, forKey: .type)
            try container.encode(value, forKey: .payload)
        case .noBannedWords(let value):
            try container.encode(Kind.noBannedWords, forKey: .type)
            try container.encode(value, forKey: .payload)
        case .stackOnly(let value):
            try container.encode(Kind.stackOnly, forKey: .type)
            try container.encode(value, forKey: .payload)
        case .genericText(let value):
            try container.encode(Kind.genericText, forKey: .type)
            try container.encode(value, forKey: .payload)
        }
    }
}

struct InvariantViolation: Codable, Identifiable {
    let id: String
    let description: String
}

enum TaskAction {
    case approvePlan
    case finish
    case validateNow
}

enum TaskArtifactType: String, Codable, CaseIterable, Identifiable {
    case text
    case plan
    case checklist
    case code
    case summary
    case researchNotes
    case finalAnswer

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = ((try? container.decode(String.self)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        self = TaskArtifactType(rawValue: raw) ?? .text
    }
}

struct TaskArtifact: Codable, Identifiable, Hashable {
    let id: String
    let type: TaskArtifactType
    let title: String
    let stage: TaskStage
    let content: String?
    let items: [String]?
    let language: String?
    let createdAt: Date
    let sourceTurnID: UUID?

    init(
        id: String = UUID().uuidString,
        type: TaskArtifactType,
        title: String,
        stage: TaskStage,
        content: String? = nil,
        items: [String]? = nil,
        language: String? = nil,
        createdAt: Date = Date(),
        sourceTurnID: UUID? = nil
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.stage = stage
        self.content = content
        self.items = items
        self.language = language
        self.createdAt = createdAt
        self.sourceTurnID = sourceTurnID
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case title
        case stage
        case content
        case items
        case language
        case createdAt
        case sourceTurnID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        type = try container.decodeIfPresent(TaskArtifactType.self, forKey: .type) ?? .text
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Artifact"
        stage = try container.decodeIfPresent(TaskStage.self, forKey: .stage) ?? .planning
        content = try container.decodeIfPresent(String.self, forKey: .content)
        items = try container.decodeIfPresent([String].self, forKey: .items)
        language = try container.decodeIfPresent(String.self, forKey: .language)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        sourceTurnID = try container.decodeIfPresent(UUID.self, forKey: .sourceTurnID)
    }
}

struct LLMResponseEnvelope: Codable {
    struct LLMArtifactPayload: Codable {
        let id: String?
        let type: TaskArtifactType
        let title: String
        let content: String?
        let items: [String]?
        let language: String?
    }

    struct Meta: Codable {
        let profileDetectionSource: String?
        let warnings: [String]?
        let transitionAccepted: Bool?
    }

    let message: String
    let profile: TaskProfile?
    let currentState: String?
    let suggestedNextState: String?
    let artifacts: [LLMArtifactPayload]
    let meta: Meta?

    private enum CodingKeys: String, CodingKey {
        case message
        case profile
        case currentState
        case suggestedNextState
        case artifacts
        case meta
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
        profile = try container.decodeIfPresent(TaskProfile.self, forKey: .profile)
        currentState = try container.decodeIfPresent(String.self, forKey: .currentState)
        suggestedNextState = try container.decodeIfPresent(String.self, forKey: .suggestedNextState)
        artifacts = try container.decodeIfPresent([LLMArtifactPayload].self, forKey: .artifacts) ?? []
        meta = try container.decodeIfPresent(Meta.self, forKey: .meta)
    }
}
