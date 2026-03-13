import Foundation

@MainActor
final class PipelineDemoViewModel: ObservableObject {
    @Published var queryText: String = ""
    @Published private(set) var screenState: PipelineDemoScreenState = .idle
    @Published private(set) var executionLogs: [PipelineExecutionLogItem]
    @Published private(set) var context: PipelineContext?
    @Published private(set) var statusText: String = "Ready to run pipeline."

    private let runner: PipelineRunner

    init(runner: PipelineRunner = PipelineRunner()) {
        self.runner = runner
        self.executionLogs = runner.initialLogs()
    }

    var endpoint: String {
        AppSettings.mcpServerURL()
    }

    var isRunning: Bool {
        if case .running = screenState {
            return true
        }
        return false
    }

    var currentStepTitle: String? {
        executionLogs.first(where: { $0.status == .running })?.title
    }

    var finalSummaryText: String? {
        context?.summaryText
    }

    var finalSavedPath: String? {
        context?.savedFilePath
    }

    var finalBytesWritten: Int? {
        context?.bytesWritten
    }

    func runPipeline() async {
        let trimmedQuery = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            screenState = .failure(PipelineRunnerError.emptyQuery.localizedDescription)
            statusText = PipelineRunnerError.emptyQuery.localizedDescription
            executionLogs = runner.initialLogs()
            context = nil
            return
        }

        screenState = .running
        statusText = "Starting pipeline..."
        executionLogs = runner.initialLogs()
        context = PipelineContext(query: trimmedQuery)

        do {
            let result = try await runner.run(query: trimmedQuery) { [weak self] logs, context in
                await MainActor.run {
                    guard let self else { return }
                    self.executionLogs = logs
                    self.context = context
                    self.statusText = Self.makeStatusText(from: logs)
                }
            }
            executionLogs = result.logs
            context = result.context
            screenState = .success
            statusText = result.context.savedFilePath.map { "Pipeline completed. File saved to \($0)" }
                ?? "Pipeline completed."
        } catch {
            screenState = .failure(error.localizedDescription)
            statusText = "Pipeline failed: \(error.localizedDescription)"
        }
    }

    private static func makeStatusText(from logs: [PipelineExecutionLogItem]) -> String {
        if let running = logs.first(where: { $0.status == .running }) {
            return "Running \(running.title)..."
        }

        if let failed = logs.first(where: { $0.status == .failed }) {
            return "Failed on \(failed.title)."
        }

        if logs.allSatisfy({ $0.status == .success }) {
            return "All pipeline steps completed."
        }

        return "Ready to run pipeline."
    }
}
