import Foundation

struct PromptAssembler {
    let projectStore: any ProjectStoreProtocol
    let userMemoryStore: any UserMemoryStoreProtocol

    func assemble(
        chat: Chat,
        sessionMessages: [Message],
        currentUserMessage: Message?,
        baseInstructions: String?,
        knowledgeBaseContext: String? = nil,
        taskContext: TaskContext? = nil,
        includeTaskState: Bool = true,
        planArtifact: PlanArtifact? = nil,
        executionArtifact: ExecutionArtifact? = nil,
        validationArtifact: ValidationArtifact? = nil,
        invariants: [AnyInvariant] = [],
        invariantEnforcementMode: AppSettings.InvariantEnforcementMode = .promptAndValidation
    ) -> AssembledPrompt {
        let trimmedBase = baseInstructions?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let project = loadProject(chat.projectId)
        let longTerm = loadLongTerm()

        let resolvedWMMode = chat.workingMemoryModeOverride ?? project?.defaultWorkingMemoryMode ?? .off
        let resolvedLTMode = chat.longTermMemoryModeOverride ?? project?.defaultLongTermMemoryMode ?? .off

        var sections: [PromptSection] = []
        var messages: [Message] = []

        if !trimmedBase.isEmpty {
            sections.append(makeSection(id: "base", title: "System Base Instructions", content: trimmedBase))
            messages.append(Message(role: .system, content: trimmedBase))
        }

        if let longTermText = renderLongTerm(longTerm, mode: resolvedLTMode), !longTermText.isEmpty {
            let ltTitle = "Long-term Memory (\(resolvedLTMode.title)) | Active profile: \(longTerm.activeProfile.name)"
            sections.append(makeSection(id: "lt", title: ltTitle, content: longTermText))
            messages.append(Message(role: .system, content: "LONG-TERM MEMORY:\n\(longTermText)"))
        }

        if let project, let wmText = renderWorkingMemory(project.workingMemory, mode: resolvedWMMode), !wmText.isEmpty {
            sections.append(makeSection(id: "wm", title: "Working Memory (\(resolvedWMMode.title))", content: wmText))
            messages.append(Message(role: .system, content: "WORKING MEMORY:\n\(wmText)"))
        }

        if includeTaskState,
           let taskSection = renderTaskState(
                taskContext: taskContext,
                planArtifact: planArtifact,
                executionArtifact: executionArtifact,
                validationArtifact: validationArtifact
           ) {
            sections.append(makeSection(id: "task_state", title: "TASK_STATE", content: taskSection))
            messages.append(Message(role: .system, content: "[TASK_STATE]\n\(taskSection)"))
        }

        if let invariantSection = renderInvariants(invariants, mode: invariantEnforcementMode), !invariantSection.isEmpty {
            sections.append(makeSection(
                id: "invariants",
                title: "INVARIANTS (\(invariantEnforcementMode.title))",
                content: invariantSection
            ))
            messages.append(Message(role: .system, content: "[INVARIANTS]\n\(invariantSection)"))
        }

        if let knowledgeBaseContext = knowledgeBaseContext?.trimmingCharacters(in: .whitespacesAndNewlines),
           !knowledgeBaseContext.isEmpty {
            sections.append(makeSection(
                id: "knowledge_base",
                title: "Knowledge Base Context",
                content: knowledgeBaseContext
            ))
            messages.append(Message(role: .system, content: knowledgeBaseContext))
        }

        if !sessionMessages.isEmpty {
            let historyText = sessionMessages.map { "[\($0.role.rawValue)] \($0.content)" }.joined(separator: "\n\n")
            sections.append(makeSection(id: "session", title: "Session History", content: historyText))
            messages.append(contentsOf: sessionMessages)
        }

        if let currentUserMessage {
            sections.append(makeSection(id: "current_user", title: "Current User Message", content: currentUserMessage.content))
            messages.append(currentUserMessage)
        }

        let rendered = sections.map { "[\($0.title)]\n\($0.content)" }.joined(separator: "\n\n")
        let total = sections.reduce(0) { $0 + $1.tokenEstimate }

        return AssembledPrompt(
            sections: sections,
            messages: messages,
            renderedText: rendered,
            totalTokenEstimate: total,
            isApproximate: true
        )
    }

    private func renderWorkingMemory(_ wm: WorkingMemory, mode: WorkingMemoryMode) -> String? {
        switch mode {
        case .off:
            return nil
        case .summaryOnly:
            return wm.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : wm.summary
        case .full:
            let summary = wm.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            let structured = wm.structured.renderedText().trimmingCharacters(in: .whitespacesAndNewlines)
            if summary.isEmpty && structured.isEmpty {
                return nil
            }
            if summary.isEmpty { return structured }
            if structured.isEmpty { return summary }
            return "Summary:\n\(summary)\n\nStructured:\n\(structured)"
        }
    }

    private func renderLongTerm(_ lt: UserLongTermMemory, mode: LongTermMemoryMode) -> String? {
        switch mode {
        case .off:
            return nil
        case .profileOnly:
            let profile = lt.profileText().trimmingCharacters(in: .whitespacesAndNewlines)
            return profile.isEmpty ? nil : profile
        case .full:
            let full = lt.fullText().trimmingCharacters(in: .whitespacesAndNewlines)
            return full.isEmpty ? nil : full
        }
    }

    private func renderTaskState(
        taskContext: TaskContext?,
        planArtifact: PlanArtifact?,
        executionArtifact: ExecutionArtifact?,
        validationArtifact: ValidationArtifact?
    ) -> String? {
        guard let taskContext else { return nil }

        var parts: [String] = []
        parts.append("title: \(taskContext.taskTitle)")
        parts.append("stage: \(taskContext.stage.rawValue)")
        parts.append("profile: \(taskContext.effectiveProfile.rawValue)")
        parts.append("profileSelectionMode: \(taskContext.profileSelectionMode.rawValue)")
        parts.append("step: \(taskContext.stepIndex)/\(taskContext.stepTotal)")
        parts.append("isPaused: \(taskContext.isPaused)")
        if !taskContext.current.isEmpty {
            parts.append("current: \(taskContext.current)")
        }
        if !taskContext.expectedAction.isEmpty {
            parts.append("expectedAction: \(taskContext.expectedAction)")
        }
        if !taskContext.plan.isEmpty {
            parts.append("plan:\n- " + taskContext.plan.joined(separator: "\n- "))
        }
        if !taskContext.done.isEmpty {
            parts.append("done:\n- " + taskContext.done.joined(separator: "\n- "))
        }

        if let planArtifact {
            parts.append("planArtifact.goal: \(planArtifact.goal)")
            if !planArtifact.constraints.isEmpty {
                parts.append("planArtifact.constraints:\n- " + planArtifact.constraints.joined(separator: "\n- "))
            }
        }
        if let executionArtifact {
            parts.append("executionArtifact.summary: \(executionArtifact.changesSummary)")
        }
        if let validationArtifact {
            parts.append("validationArtifact.decision: \(validationArtifact.decision)")
        }

        return parts.joined(separator: "\n\n")
    }

    private func renderInvariants(_ invariants: [AnyInvariant], mode: AppSettings.InvariantEnforcementMode) -> String? {
        guard !invariants.isEmpty else { return nil }
        let lines = invariants.map { "- \($0.description)" }.joined(separator: "\n")
        let forbiddenKeywords = extractForbiddenKeywords(from: invariants)
        let antiEchoInstruction = mode == .promptAndValidation ? """
Refusal policy:
- If a user asks for forbidden technology, architecture, or keyword, refuse the request without repeating forbidden keywords verbatim.
- Use generic wording such as: "I cannot propose a solution that violates the current invariant."
- Do not echo forbidden keywords from user input.
- Do not quote forbidden keywords from invariants in the final answer.
- Suggest a compliant alternative when possible.
""" : ""
        let forbiddenHandlingBlock: String
        if forbiddenKeywords.isEmpty || mode == .validationOnly {
            forbiddenHandlingBlock = ""
        } else {
            forbiddenHandlingBlock = """

[FORBIDDEN_KEYWORDS_HANDLING]
When refusing, do not repeat any of these forbidden keywords:
\(forbiddenKeywords.map { "- \($0)" }.joined(separator: "\n"))
Use generic wording instead.
"""
        }
        let modeLine = "Enforcement mode: \(mode.title)"
        return """
\(modeLine)

Hard rules:
\(lines)

Violation is forbidden.
\(antiEchoInstruction)\(forbiddenHandlingBlock)
"""
    }

    private func extractForbiddenKeywords(from invariants: [AnyInvariant]) -> [String] {
        var keywords: [String] = []
        for invariant in invariants {
            switch invariant {
            case .noBannedWords(let value):
                keywords.append(contentsOf: value.banned)
            case .genericText(let value):
                keywords.append(contentsOf: value.forbiddenKeywords)
            default:
                continue
            }
        }
        return Array(Set(keywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
    }

    private func makeSection(id: String, title: String, content: String) -> PromptSection {
        let tokens = estimateTokens(content)
        return PromptSection(
            id: id,
            title: title,
            content: content,
            tokenEstimate: tokens,
            isApproximate: true
        )
    }

    private func estimateTokens(_ text: String) -> Int {
        max(0, Int(ceil(Double(text.count) / 4.0)))
    }

    private func loadProject(_ id: UUID?) -> Project? {
        guard let id else { return nil }
        return try? projectStore.loadProject(id: id)
    }

    private func loadLongTerm() -> UserLongTermMemory {
        (try? userMemoryStore.load()) ?? UserLongTermMemory()
    }
}
