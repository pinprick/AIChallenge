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
    var invariants: [AnyInvariant]
    var defaultWorkingMemoryMode: WorkingMemoryMode
    var defaultLongTermMemoryMode: LongTermMemoryMode
    let createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        details: String = "",
        workingMemory: WorkingMemory = .init(),
        invariants: [AnyInvariant] = [],
        defaultWorkingMemoryMode: WorkingMemoryMode = .summaryOnly,
        defaultLongTermMemoryMode: LongTermMemoryMode = .profileOnly,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.details = details
        self.workingMemory = workingMemory
        self.invariants = invariants
        self.defaultWorkingMemoryMode = defaultWorkingMemoryMode
        self.defaultLongTermMemoryMode = defaultLongTermMemoryMode
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case details
        case workingMemory
        case invariants
        case defaultWorkingMemoryMode
        case defaultLongTermMemoryMode
        case createdAt
        case updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        details = try container.decodeIfPresent(String.self, forKey: .details) ?? ""
        workingMemory = try container.decodeIfPresent(WorkingMemory.self, forKey: .workingMemory) ?? .init()
        invariants = try container.decodeIfPresent([AnyInvariant].self, forKey: .invariants) ?? []
        defaultWorkingMemoryMode = try container.decodeIfPresent(WorkingMemoryMode.self, forKey: .defaultWorkingMemoryMode) ?? .summaryOnly
        defaultLongTermMemoryMode = try container.decodeIfPresent(LongTermMemoryMode.self, forKey: .defaultLongTermMemoryMode) ?? .profileOnly
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

struct UserProfile: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var language: String
    var tone: String
    var verbosity: String
    var style: String
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String = "Default",
        language: String = "",
        tone: String = "",
        verbosity: String = "",
        style: String = "",
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.language = language
        self.tone = tone
        self.verbosity = verbosity
        self.style = style
        self.updatedAt = updatedAt
    }
}

struct UserLongTermMemory: Codable {
    var profiles: [UserProfile]
    var activeProfileId: UUID
    var facts: [String]
    var policies: [String]
    var updatedAt: Date

    init(
        profiles: [UserProfile] = [UserProfile(name: "Default")],
        activeProfileId: UUID? = nil,
        facts: [String] = [],
        policies: [String] = [],
        updatedAt: Date = Date()
    ) {
        let safeProfiles = profiles.isEmpty ? [UserProfile(name: "Default")] : profiles
        self.profiles = safeProfiles
        self.activeProfileId = activeProfileId ?? safeProfiles.first!.id
        self.facts = facts
        self.policies = policies
        self.updatedAt = updatedAt
        ensureValidActiveProfile()
    }

    private enum CodingKeys: String, CodingKey {
        case profiles
        case activeProfileId
        case facts
        case policies
        case updatedAt
        case language
        case tone
        case verbosity
        case style
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let decodedProfiles = try container.decodeIfPresent([UserProfile].self, forKey: .profiles)
        let legacyLanguage = try container.decodeIfPresent(String.self, forKey: .language) ?? ""
        let legacyTone = try container.decodeIfPresent(String.self, forKey: .tone) ?? ""
        let legacyVerbosity = try container.decodeIfPresent(String.self, forKey: .verbosity) ?? ""
        let legacyStyle = try container.decodeIfPresent(String.self, forKey: .style) ?? ""

        if let decodedProfiles, !decodedProfiles.isEmpty {
            profiles = decodedProfiles
            activeProfileId = try container.decodeIfPresent(UUID.self, forKey: .activeProfileId) ?? decodedProfiles.first!.id
        } else {
            // Migration from legacy single-profile storage.
            let migrated = UserProfile(
                name: "Default",
                language: legacyLanguage,
                tone: legacyTone,
                verbosity: legacyVerbosity,
                style: legacyStyle
            )
            profiles = [migrated]
            activeProfileId = migrated.id
        }

        facts = try container.decodeIfPresent([String].self, forKey: .facts) ?? []
        policies = try container.decodeIfPresent([String].self, forKey: .policies) ?? []
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        ensureValidActiveProfile()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(profiles, forKey: .profiles)
        try container.encode(activeProfileId, forKey: .activeProfileId)
        try container.encode(facts, forKey: .facts)
        try container.encode(policies, forKey: .policies)
        try container.encode(updatedAt, forKey: .updatedAt)
    }

    mutating func ensureValidActiveProfile() {
        if profiles.isEmpty {
            let fallback = UserProfile(name: "Default")
            profiles = [fallback]
            activeProfileId = fallback.id
            return
        }
        if !profiles.contains(where: { $0.id == activeProfileId }) {
            activeProfileId = profiles.first!.id
        }
    }

    var activeProfile: UserProfile {
        profiles.first(where: { $0.id == activeProfileId }) ?? profiles.first!
    }

    mutating func updateActiveProfile(_ mutate: (inout UserProfile) -> Void) {
        ensureValidActiveProfile()
        guard let index = profiles.firstIndex(where: { $0.id == activeProfileId }) else { return }
        mutate(&profiles[index])
        profiles[index].updatedAt = Date()
        updatedAt = Date()
    }

    func profileText() -> String {
        let profile = activeProfile
        let languageInstruction: String? = {
            let language = profile.language.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !language.isEmpty else { return nil }
            return """
Response language: \(language).
Always respond in this language regardless of the language of the user's message.
"""
        }()

        return [
            languageInstruction,
            profile.tone.isEmpty ? nil : "Tone: \(profile.tone)",
            profile.verbosity.isEmpty ? nil : "Verbosity: \(profile.verbosity)",
            profile.style.isEmpty ? nil : "Style: \(profile.style)"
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
