#if canImport(XCTest)
import XCTest
@testable import APIClient

final class TaskStateMachineTests: XCTestCase {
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
}
#endif
