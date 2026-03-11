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

        let scheduleKeywords = [
            "каждый час", "каждый день", "каждую неделю", "раз в", "по расписанию",
            "периодически", "напоминай", "напомни", "уведомляй", "сообщай мне",
            "через ", "every hour", "every day", "every week", "periodically",
            "remind me", "notify me", "schedule", "regularly", "summary every",
            "monitor", "следи", "следить", "регулярно", "с интервалом"
        ]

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

        let scheduleScore = score(text, keywords: scheduleKeywords)
        let devScore = score(text, keywords: developmentKeywords)
        let researchScore = score(text, keywords: researchKeywords)

        if scheduleScore > 0 {
            return .schedule
        }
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
        case .schedule:
            return """
Profile: schedule. This profile is for delayed or recurring planner tasks.
Return strict JSON only for the schedule response schema.
- If the user is asking for a delayed or periodic task, return intent=create_schedule and fill schedule.
- Do not produce a long natural-language answer when schedule fits.
- If the request is not actually a scheduler task, still return structured JSON with intent=not_schedule and a short assistantMessage.
"""
        case .simple:
            return "Profile: simple. Prefer concise direct answers without over-complication."
        }
    }
}
