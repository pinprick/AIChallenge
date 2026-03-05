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
