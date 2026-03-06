import Foundation

enum TaskStage: String, Codable, CaseIterable {
    case planning
    case execution
    case validation
    case done
}

struct TaskContext: Codable, Identifiable {
    let id: UUID
    var taskTitle: String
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
