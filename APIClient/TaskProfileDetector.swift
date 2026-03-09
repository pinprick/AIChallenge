import Foundation

protocol TaskProfileDetecting {
    func detectProfile(for userInput: String) async -> TaskProfile
}

struct TaskProfileDetector: TaskProfileDetecting {
    func detectProfile(for userInput: String) async -> TaskProfile {
        TaskProfileDetector.detectProfileSync(for: userInput)
    }

    static func detectProfileSync(for userInput: String) -> TaskProfile {
        let text = userInput.lowercased()

        let developmentKeywords = [
            "swift", "swiftui", "ios", "xcode", "code", "implementation", "bug",
            "refactor", "api", "build", "test", "ci", "integration",
            "реализ", "код", "баг", "рефактор", "интеграц", "тест"
        ]

        let researchKeywords = [
            "research", "analyze", "analysis", "compare", "comparison", "pros", "cons",
            "investigate", "study", "overview", "vector database", "benchmark",
            "исслед", "анализ", "сравн", "обзор", "изучи", "вариант"
        ]

        let devScore = score(text, keywords: developmentKeywords)
        let researchScore = score(text, keywords: researchKeywords)

        if devScore > researchScore, devScore > 0 {
            return .development
        }
        if researchScore > devScore, researchScore > 0 {
            return .research
        }
        return .simple
    }

    private static func score(_ text: String, keywords: [String]) -> Int {
        keywords.reduce(0) { partial, keyword in
            partial + (text.contains(keyword) ? 1 : 0)
        }
    }
}

struct TaskProfileInstructionProvider {
    static func instruction(for profile: TaskProfile) -> String {
        switch profile {
        case .development:
            return "Profile: development. Focus on implementation planning, technical steps, code-quality checks, validation."
        case .research:
            return "Profile: research. Focus on information gathering, options comparison, hypotheses, findings, conclusions."
        case .simple:
            return "Profile: simple. Prefer concise direct answers without over-complication."
        }
    }
}
