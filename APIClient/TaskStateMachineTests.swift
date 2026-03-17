#if canImport(XCTest)
import XCTest
@testable import APIClient

final class TaskStateMachineTests: XCTestCase {
    func testProfileDetectionScenarios() async {
        let detector = TaskProfileDetector()
        let scheduleRecurring = await detector.detectProfile(for: "Сообщай мне прогноз погоды для Новосибирска каждый час")
        let scheduleDelayed = await detector.detectProfile(for: "Напомни мне через 30 минут выпить воды")
        let development = await detector.detectProfile(for: "Помоги реализовать экран логина на SwiftUI")
        let research = await detector.detectProfile(for: "Собери информацию и сравни лучшие vector databases")
        let simple = await detector.detectProfile(for: "Придумай короткий текст поздравления")

        XCTAssertEqual(scheduleRecurring, .schedule)
        XCTAssertEqual(scheduleDelayed, .schedule)
        XCTAssertEqual(development, .development)
        XCTAssertEqual(research, .research)
        XCTAssertEqual(simple, .simple)
    }

    func testProfileDetectionRequestedScenarios() async {
        let detector = TaskProfileDetector()

        let development = await detector.detectProfile(for: "Разработай iOS приложение для заметок")
        let research = await detector.detectProfile(for: "Сравни векторные базы данных")
        let simple = await detector.detectProfile(for: "Посоветуй фильм на вечер")

        XCTAssertEqual(development, .development)
        XCTAssertEqual(research, .research)
        XCTAssertEqual(simple, .simple)
    }

    func testManualProfileOverridesAutoDetected() {
        var context = TaskContext()
        context.profileSelectionMode = .auto
        context.profileAutoDetected = .development
        XCTAssertEqual(context.effectiveProfile, .development)

        context.profileSelectionMode = .manual
        context.profileManuallySelected = .research
        XCTAssertEqual(context.effectiveProfile, .research)
    }

    func testConversationModeUsesSimpleOnlyForSimpleProfile() {
        XCTAssertEqual(TaskProfile.simple.conversationMode, .simpleChat)
        XCTAssertEqual(TaskProfile.development.conversationMode, .structuredTask)
        XCTAssertEqual(TaskProfile.research.conversationMode, .structuredTask)
        XCTAssertEqual(TaskProfile.schedule.conversationMode, .structuredTask)
    }

    func testPauseResumeKeepsStage() {
        var task = TaskContext(stage: .execution)
        TaskStateMachine.pause(&task, paused: true)
        XCTAssertTrue(task.isPaused)
        XCTAssertEqual(task.stage, .execution)

        TaskStateMachine.pause(&task, paused: false)
        XCTAssertFalse(task.isPaused)
        XCTAssertEqual(task.stage, .execution)
    }

    func testPlanningApprovalGate() {
        var task = TaskContext(stage: .planning, isPlanComplete: false)
        TaskStateMachine.applyUserAction(.approvePlan, task: &task)
        XCTAssertEqual(task.stage, .planning)

        task.isPlanComplete = true
        TaskStateMachine.applyUserAction(.approvePlan, task: &task)
        XCTAssertEqual(task.stage, .execution)
    }

    func testInvariantFailureDoesNotAdvanceStage() {
        var task = TaskContext(stage: .execution)
        let invariant = AnyInvariant.noBannedWords(.init(banned: ["forbidden"]))
        let violations = InvariantsEngine().violations(for: "forbidden output", invariants: [invariant])
        XCTAssertFalse(violations.isEmpty)
        XCTAssertEqual(task.stage, .execution)
    }

    func testGenericTextInvariantPassesWhenNoForbiddenAndRequiredPresent() {
        let invariant = GenericTextInvariant(
            name: "Stack",
            description: "No ObjC, must mention Swift",
            forbiddenKeywords: ["Objective-C", "ObjC"],
            requiredKeywords: ["Swift"]
        )
        XCTAssertTrue(invariant.check(responseText: "Use Swift and SwiftUI for this app."))
    }

    func testGenericTextInvariantFailsWhenForbiddenKeywordPresent() {
        let invariant = GenericTextInvariant(
            name: "DisallowedStack",
            description: "Objective-C is forbidden",
            forbiddenKeywords: ["Objective-C", "Objective C", "ObjC"],
            requiredKeywords: []
        )
        XCTAssertFalse(invariant.check(responseText: "Implement this module in Objective-C."))
    }

    func testGenericTextInvariantMatchingIsCaseInsensitive() {
        let invariant = GenericTextInvariant(
            name: "DisallowedStack",
            description: "Objective-C is forbidden",
            forbiddenKeywords: ["objective-c"],
            requiredKeywords: ["swift"]
        )
        XCTAssertFalse(invariant.check(responseText: "We can keep OBJECTIVE-C here."))
        XCTAssertFalse(invariant.check(responseText: "Use Kotlin only."))
        XCTAssertTrue(invariant.check(responseText: "Use SWIFT only."))
    }

    func testGenericInvariantViolationDoesNotAdvanceTaskState() {
        var task = TaskContext(stage: .execution)
        let invariant = AnyInvariant.genericText(
            GenericTextInvariant(
                name: "DisallowedStack",
                description: "Objective-C is forbidden",
                forbiddenKeywords: ["Objective-C"],
                requiredKeywords: []
            )
        )
        let violations = InvariantsEngine().violations(for: "Let's write this in objective-c.", invariants: [invariant])
        XCTAssertEqual(task.stage, .execution)
        XCTAssertFalse(violations.isEmpty)
    }

    func testExecutionReadyTransitionsToValidation() {
        let json = """
        {"executionDelta":{"changesSummary":"ok","filesChanged":[],"commandsToRun":[],"notes":"","openIssues":[]},"isReadyForValidation":true,"nextExpectedAction":"validate"}
        """
        var task = TaskContext(stage: .execution)
        var plan: PlanArtifact?
        var execution: ExecutionArtifact?
        var validation: ValidationArtifact?

        let result = TaskStateMachine.applyModelOutput(
            responseText: json,
            task: &task,
            planArtifact: &plan,
            executionArtifact: &execution,
            validationArtifact: &validation
        )

        XCTAssertFalse(result.parseFailed)
        XCTAssertEqual(task.stage, .validation)
    }

    func testLLMEnvelopeParsesArtifactsAndControlJSON() {
        let raw = """
        {
          "message": "Готово",
          "profile": "development",
          "currentState": "execution",
          "suggestedNextState": "validation",
          "artifacts": [
            {
              "type": "code",
              "title": "Swift code",
              "content": "print(\\"ok\\")",
              "language": "swift"
            }
          ],
          "control": {
            "executionDelta": {
              "changesSummary": "updated",
              "filesChanged": [],
              "commandsToRun": [],
              "notes": "",
              "openIssues": []
            },
            "isReadyForValidation": true,
            "nextExpectedAction": "validate"
          }
        }
        """

        let parsed = LLMResponseParser.parse(raw)
        XCTAssertNotNil(parsed.rawJSON)
        XCTAssertNotNil(parsed.envelope)
        XCTAssertEqual(parsed.envelope?.artifacts.count, 1)
        XCTAssertTrue(parsed.controlJSON?.contains("executionDelta") == true)
    }

    func testLLMEnvelopeMissingArtifactsDefaultsToEmptyArray() {
        let raw = """
        {
          "message": "ok",
          "profile": "simple",
          "control": {
            "resultSummary": "done"
          }
        }
        """

        let parsed = LLMResponseParser.parse(raw)
        XCTAssertEqual(parsed.envelope?.artifacts.count, 0)
    }

    func testUnknownArtifactTypeFallsBackToText() {
        let raw = """
        {
          "message": "ok",
          "profile": "simple",
          "artifacts": [
            {
              "type": "unknownType",
              "title": "Any",
              "content": "Data"
            }
          ],
          "control": {
            "resultSummary": "done"
          }
        }
        """

        let parsed = LLMResponseParser.parse(raw)
        XCTAssertEqual(parsed.envelope?.artifacts.first?.type, .text)
    }

    func testInvalidJSONDoesNotCrashParser() {
        let parsed = LLMResponseParser.parse("not json")
        XCTAssertNil(parsed.rawJSON)
        XCTAssertNil(parsed.envelope)
        XCTAssertNil(parsed.scheduleResponse)
        XCTAssertNil(parsed.controlJSON)
    }

    func testPromptAssemblerCanSkipTaskStateForSimpleChat() {
        let assembler = PromptAssembler(
            projectStore: TestProjectStore(),
            userMemoryStore: TestUserMemoryStore()
        )
        let chat = Chat(taskContext: TaskContext(profile: .simple, profileSelectionMode: .manual, profileManuallySelected: .simple))

        let assembled = assembler.assemble(
            chat: chat,
            sessionMessages: [Message(role: .user, content: "Hi")],
            currentUserMessage: nil,
            baseInstructions: "Base",
            taskContext: chat.taskContext,
            includeTaskState: false
        )

        XCTAssertFalse(assembled.sections.contains { $0.id == "task_state" })
        XCTAssertFalse(assembled.messages.contains { $0.role == .system && $0.content.contains("[TASK_STATE]") })
    }

    func testScheduleResponseDecodesCreateSchedule() {
        let raw = """
        {
          "intent": "create_schedule",
          "assistantMessage": "Буду готовить сводку каждый час.",
          "schedule": {
            "kind": "weather",
            "title": "Погода Новосибирск",
            "prompt": "Собирай прогноз погоды для Новосибирска",
            "intervalMinutes": 60,
            "runAt": null,
            "parameters": [
              {
                "key": "city",
                "valueType": "string",
                "stringValue": "Novosibirsk",
                "numberValue": null,
                "boolValue": null,
                "jsonValue": null
              }
            ]
          }
        }
        """

        let parsed = LLMResponseParser.parse(raw, expectedProfile: .schedule)

        XCTAssertEqual(parsed.scheduleResponse?.intent, .createSchedule)
        XCTAssertEqual(parsed.scheduleResponse?.assistantMessage, "Буду готовить сводку каждый час.")
        XCTAssertEqual(parsed.scheduleResponse?.schedule?.kind, .weather)
        XCTAssertEqual(parsed.scheduleResponse?.schedule?.intervalMinutes, 60)
        XCTAssertEqual(parsed.scheduleResponse?.schedule?.parameters["city"]?.stringValue, "Novosibirsk")
    }

    func testScheduleResponseDecodesNotSchedule() {
        let raw = """
        {
          "intent": "not_schedule",
          "assistantMessage": "Это не задача планировщика.",
          "schedule": null
        }
        """

        let parsed = LLMResponseParser.parse(raw, expectedProfile: .schedule)

        XCTAssertEqual(parsed.scheduleResponse?.intent, .notSchedule)
        XCTAssertEqual(parsed.scheduleResponse?.assistantMessage, "Это не задача планировщика.")
        XCTAssertNil(parsed.scheduleResponse?.schedule)
    }

    func testScheduleResponseInvalidJSONLeavesScheduleNil() {
        let raw = """
        {
          "intent": "create_schedule",
          "assistantMessage": "missing schedule"
        }
        """

        let parsed = LLMResponseParser.parse(raw, expectedProfile: .schedule)

        XCTAssertNotNil(parsed.rawJSON)
        XCTAssertNil(parsed.scheduleResponse)
    }

    func testArtifactDeduplicationByTypeTitleContentStage() {
        var chat = Chat()
        let artifact = TaskArtifact(
            id: "a1",
            type: .plan,
            title: "Plan",
            stage: .planning,
            content: "Step 1"
        )
        let duplicate = TaskArtifact(
            id: "a2",
            type: .plan,
            title: "Plan",
            stage: .planning,
            content: "Step 1"
        )
        chat.appendArtifactsDeduplicated([artifact])
        chat.appendArtifactsDeduplicated([duplicate])
        XCTAssertEqual(chat.taskArtifacts.count, 1)
    }

    func testProfileAndSelectionModePersistThroughSerialization() throws {
        var chat = Chat()
        chat.taskContext = TaskContext(
            taskTitle: "Test",
            profile: .simple,
            profileSelectionMode: .manual,
            profileAutoDetected: .development,
            profileManuallySelected: .research,
            stage: .planning
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(chat)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let restored = try decoder.decode(Chat.self, from: data)
        XCTAssertEqual(restored.taskContext?.profileSelectionMode, .manual)
        XCTAssertEqual(restored.taskContext?.profileManuallySelected, .research)
        XCTAssertEqual(restored.taskContext?.effectiveProfile, .research)
    }
}

private struct TestProjectStore: ProjectStoreProtocol {
    func createProject(name: String) throws -> Project { Project(name: name) }
    func loadProjects() throws -> [Project] { [] }
    func loadProject(id: UUID) throws -> Project { throw OpenAIClientError.requestFailed }
    func saveProject(_ project: Project) throws {}
    func deleteProject(id: UUID) throws {}
}

private struct TestUserMemoryStore: UserMemoryStoreProtocol {
    func load() throws -> UserLongTermMemory { UserLongTermMemory() }
    func save(_ memory: UserLongTermMemory) throws {}
}
#endif
