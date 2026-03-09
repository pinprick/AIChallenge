import Foundation

enum TaskTransitionError: Error {
    case paused
    case invalidJSON
}

struct StageApplyResult {
    let parseFailed: Bool
    let parseError: String?
}

struct InvariantsEngine {
    func violations(for text: String, invariants: [AnyInvariant]) -> [InvariantViolation] {
        invariants.compactMap { invariant in
            guard !invariant.check(responseText: text) else { return nil }
            return InvariantViolation(
                id: invariant.id,
                description: violationDescription(for: invariant, text: text)
            )
        }
    }

    func violationsInstruction(_ violations: [InvariantViolation]) -> String {
        let list = violations.map { "- \($0.description)" }.joined(separator: "\n")
        return """
[VIOLATIONS]
\(list)

Fix the answer to satisfy invariants. Output JSON only.
"""
    }

    private func violationDescription(for invariant: AnyInvariant, text: String) -> String {
        switch invariant {
        case .genericText(let value):
            let lowered = text.lowercased()
            let foundForbidden = value.forbiddenKeywords.filter { keyword in
                let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmed.isEmpty && lowered.contains(trimmed.lowercased())
            }
            let missingRequired = value.requiredKeywords.filter { keyword in
                let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmed.isEmpty && !lowered.contains(trimmed.lowercased())
            }

            var parts: [String] = []
            if !foundForbidden.isEmpty {
                parts.append("forbidden found: \(foundForbidden.joined(separator: ", "))")
            }
            if !missingRequired.isEmpty {
                parts.append("required missing: \(missingRequired.joined(separator: ", "))")
            }
            let details = parts.joined(separator: "; ")
            return details.isEmpty ? invariant.description : "\(value.name): \(details)"
        default:
            return invariant.description
        }
    }
}

enum StagePromptFactory {
    static func prompt(
        for stage: TaskStage,
        effectiveProfile: TaskProfile = .simple,
        profileSource: TaskProfileSelectionMode = .auto
    ) -> String {
        """
[TASK_STAGE]
Current stage: \(stage.rawValue).
Effective profile: \(effectiveProfile.rawValue) (\(profileSource.rawValue)).
Return strict JSON only with unified schema:
{
  "message": String,
  "profile": "development"|"research"|"simple",
  "currentState": "\(stage.rawValue)",
  "suggestedNextState": String,
  "artifacts": [
    {
      "id": String,
      "type": "text"|"plan"|"checklist"|"code"|"summary"|"researchNotes"|"finalAnswer",
      "title": String,
      "content": String?,
      "items": [String]?,
      "language": String?
    }
  ],
  "control": \(controlSchema(for: stage)),
  "meta": {
    "profileDetectionSource": "auto"|"manual",
    "warnings": [String],
    "transitionAccepted": Bool
  }
}
Rules:
- State-machine transitions are mandatory and cannot be bypassed.
- Put user-facing outputs in artifacts.
- If no artifact produced, return empty artifacts array.
"""
    }

    private static func controlSchema(for stage: TaskStage) -> String {
        switch stage {
        case .planning:
            return #"{ "planArtifact": { "goal": String, "assumptions": [String], "constraints": [String], "steps": [String], "acceptanceCriteria": [String], "questions": [String], "risks": [String] }, "isPlanComplete": Bool, "nextExpectedAction": String }"#
        case .execution:
            return #"{ "executionDelta": { "changesSummary": String, "filesChanged": [String], "commandsToRun": [String], "notes": String, "openIssues": [String] }, "isReadyForValidation": Bool, "nextExpectedAction": String }"#
        case .validation:
            return #"{ "validationArtifact": { "checklistResults": [String], "testsStatus": String, "deviations": [String], "decision": "pass"|"needsFixes", "fixesNeeded": [String] }, "decision": "pass"|"needsFixes", "nextExpectedAction": String }"#
        case .done:
            return #"{ "resultSummary": String }"#
        }
    }
}

struct TaskStateMachine {
    static func pause(_ task: inout TaskContext, paused: Bool) {
        task.isPaused = paused
        task.pausedAt = paused ? Date() : nil
        task.lastUpdated = Date()
    }

    static func applyUserAction(_ action: TaskAction, task: inout TaskContext) {
        switch action {
        case .approvePlan:
            task.expectedAction = "Plan approved. Continue with execution."
            if task.stage == .planning, task.isPlanComplete {
                task.stage = .execution
                task.stepIndex = min(max(1, task.stepIndex == 0 ? 1 : task.stepIndex), max(task.stepTotal, 1))
                task.current = currentStep(plan: task.plan, index: task.stepIndex)
            }
        case .finish:
            task.expectedAction = "Finish requested."
            if task.stage == .validation,
               task.validationDecision?.lowercased() == "pass" {
                task.stage = .done
            }
        case .validateNow:
            if task.stage == .execution {
                task.stage = .validation
            }
        }
        task.lastUpdated = Date()
    }

    static func applyModelOutput(
        responseText: String,
        task: inout TaskContext,
        planArtifact: inout PlanArtifact?,
        executionArtifact: inout ExecutionArtifact?,
        validationArtifact: inout ValidationArtifact?
    ) -> StageApplyResult {
        guard let jsonText = extractJSONObject(from: responseText) else {
            task.expectedAction = "Model output invalid JSON, please retry"
            task.lastUpdated = Date()
            return StageApplyResult(parseFailed: true, parseError: "Missing JSON object")
        }

        do {
            switch task.stage {
            case .planning:
                let payload = try decode(PlanningPayload.self, from: jsonText)
                planArtifact = payload.planArtifact
                task.plan = payload.planArtifact.steps
                task.stepTotal = payload.planArtifact.steps.count
                task.stepIndex = task.stepTotal > 0 ? 1 : 0
                task.current = currentStep(plan: task.plan, index: task.stepIndex)
                task.isPlanComplete = payload.isPlanComplete
                task.expectedAction = payload.nextExpectedAction
            case .execution:
                let payload = try decode(ExecutionPayload.self, from: jsonText)
                executionArtifact = payload.executionDelta
                task.isReadyForValidation = payload.isReadyForValidation
                task.expectedAction = payload.nextExpectedAction
                if task.isReadyForValidation {
                    task.stage = .validation
                } else {
                    advanceExecutionStep(task: &task)
                }
            case .validation:
                let payload = try decode(ValidationPayload.self, from: jsonText)
                validationArtifact = payload.validationArtifact
                task.validationDecision = payload.decision
                task.expectedAction = payload.nextExpectedAction
                if payload.decision == "needsFixes" {
                    task.stage = .execution
                }
            case .done:
                let payload = try decode(DonePayload.self, from: jsonText)
                task.expectedAction = payload.resultSummary
            }

            task.lastUpdated = Date()
            return StageApplyResult(parseFailed: false, parseError: nil)
        } catch {
            task.expectedAction = "Model output invalid JSON, please retry"
            task.lastUpdated = Date()
            return StageApplyResult(parseFailed: true, parseError: error.localizedDescription)
        }
    }

    private static func advanceExecutionStep(task: inout TaskContext) {
        guard task.stepTotal > 0 else { return }
        let safeIndex = max(1, min(task.stepIndex, task.stepTotal))
        task.stepIndex = min(task.stepTotal, safeIndex + 1)
        task.current = currentStep(plan: task.plan, index: task.stepIndex)
        if !task.current.isEmpty, !task.done.contains(task.current) {
            task.done.append(task.current)
        }
    }

    private static func currentStep(plan: [String], index: Int) -> String {
        guard index > 0, index <= plan.count else { return "" }
        return plan[index - 1]
    }

    private static func decode<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        let data = Data(text.utf8)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func extractJSONObject(from text: String) -> String? {
        let cleaned = text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let first = cleaned.firstIndex(of: "{"),
              let last = cleaned.lastIndex(of: "}") else {
            return nil
        }
        return String(cleaned[first...last])
    }
}

private struct PlanningPayload: Codable {
    let planArtifact: PlanArtifact
    let isPlanComplete: Bool
    let nextExpectedAction: String
}

private struct ExecutionPayload: Codable {
    let executionDelta: ExecutionArtifact
    let isReadyForValidation: Bool
    let nextExpectedAction: String
}

private struct ValidationPayload: Codable {
    let validationArtifact: ValidationArtifact
    let decision: String
    let nextExpectedAction: String
}

private struct DonePayload: Codable {
    let resultSummary: String
}
