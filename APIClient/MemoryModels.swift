import Foundation

enum WorkingMemoryMode: String, Codable, CaseIterable, Identifiable {
    case off
    case summaryOnly
    case full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .summaryOnly: return "Summary only"
        case .full: return "Full"
        }
    }
}

enum LongTermMemoryMode: String, Codable, CaseIterable, Identifiable {
    case off
    case profileOnly
    case full

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .profileOnly: return "Profile only"
        case .full: return "Full"
        }
    }
}

struct WorkingMemoryStructured: Codable {
    var goal: String
    var constraints: [String]
    var decisions: [String]
    var todo: [String]
    var glossary: [String]
    var artifacts: [String]
    var status: String

    init(
        goal: String = "",
        constraints: [String] = [],
        decisions: [String] = [],
        todo: [String] = [],
        glossary: [String] = [],
        artifacts: [String] = [],
        status: String = ""
    ) {
        self.goal = goal
        self.constraints = constraints
        self.decisions = decisions
        self.todo = todo
        self.glossary = glossary
        self.artifacts = artifacts
        self.status = status
    }

    func renderedText() -> String {
        var lines: [String] = []
        if !goal.isEmpty { lines.append("Goal: \(goal)") }
        if !constraints.isEmpty { lines.append("Constraints:\n- " + constraints.joined(separator: "\n- ")) }
        if !decisions.isEmpty { lines.append("Decisions:\n- " + decisions.joined(separator: "\n- ")) }
        if !todo.isEmpty { lines.append("TODO:\n- " + todo.joined(separator: "\n- ")) }
        if !glossary.isEmpty { lines.append("Glossary:\n- " + glossary.joined(separator: "\n- ")) }
        if !artifacts.isEmpty { lines.append("Artifacts:\n- " + artifacts.joined(separator: "\n- ")) }
        if !status.isEmpty { lines.append("Status: \(status)") }
        return lines.joined(separator: "\n\n")
    }
}

struct WorkingMemory: Codable {
    var summary: String
    var structured: WorkingMemoryStructured
    var updatedAt: Date

    init(summary: String = "", structured: WorkingMemoryStructured = .init(), updatedAt: Date = Date()) {
        self.summary = summary
        self.structured = structured
        self.updatedAt = updatedAt
    }
}

struct Project: Codable, Identifiable {
    let id: UUID
    var name: String
    var details: String
    var workingMemory: WorkingMemory
    var defaultWorkingMemoryMode: WorkingMemoryMode
    var defaultLongTermMemoryMode: LongTermMemoryMode
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        details: String = "",
        workingMemory: WorkingMemory = .init(),
        defaultWorkingMemoryMode: WorkingMemoryMode = .summaryOnly,
        defaultLongTermMemoryMode: LongTermMemoryMode = .profileOnly,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.details = details
        self.workingMemory = workingMemory
        self.defaultWorkingMemoryMode = defaultWorkingMemoryMode
        self.defaultLongTermMemoryMode = defaultLongTermMemoryMode
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct UserLongTermMemory: Codable {
    var language: String
    var tone: String
    var verbosity: String
    var style: String
    var facts: [String]
    var policies: [String]
    var updatedAt: Date

    init(
        language: String = "",
        tone: String = "",
        verbosity: String = "",
        style: String = "",
        facts: [String] = [],
        policies: [String] = [],
        updatedAt: Date = Date()
    ) {
        self.language = language
        self.tone = tone
        self.verbosity = verbosity
        self.style = style
        self.facts = facts
        self.policies = policies
        self.updatedAt = updatedAt
    }

    func profileText() -> String {
        [
            language.isEmpty ? nil : "Language: \(language)",
            tone.isEmpty ? nil : "Tone: \(tone)",
            verbosity.isEmpty ? nil : "Verbosity: \(verbosity)",
            style.isEmpty ? nil : "Style: \(style)"
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
    }

    func fullText() -> String {
        var parts: [String] = []
        let profile = profileText()
        if !profile.isEmpty {
            parts.append("Profile:\n\(profile)")
        }
        if !facts.isEmpty {
            parts.append("Facts:\n- " + facts.joined(separator: "\n- "))
        }
        if !policies.isEmpty {
            parts.append("Policies:\n- " + policies.joined(separator: "\n- "))
        }
        return parts.joined(separator: "\n\n")
    }
}

struct PromptSection: Identifiable {
    let id: String
    let title: String
    let content: String
    let tokenEstimate: Int
    let isApproximate: Bool
}

struct AssembledPrompt {
    let sections: [PromptSection]
    let messages: [Message]
    let renderedText: String
    let totalTokenEstimate: Int
    let isApproximate: Bool
}

enum WorkingMemorySaveType: String, CaseIterable, Identifiable {
    case goal
    case constraint
    case decision
    case todo
    case glossary
    case artifact

    var id: String { rawValue }
}

enum LongTermSaveType: String, CaseIterable, Identifiable {
    case preference
    case fact
    case policy

    var id: String { rawValue }
}

