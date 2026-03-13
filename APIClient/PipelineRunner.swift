import Foundation

final class PipelineRunner {
    typealias ProgressHandler = ([PipelineExecutionLogItem], PipelineContext) async -> Void

    private let steps: [PipelineStep]

    init(
        toolService: any PipelineToolServicing = PipelineToolService(),
        endpointProvider: @escaping () -> String = { AppSettings.mcpServerURL() }
    ) {
        self.steps = [
            PipelineStep(
                id: "search",
                title: "Search",
                toolName: "search",
                makeInputPreview: { context in
                    """
                    query: \(context.query)
                    limit: 5
                    """
                },
                execute: { context in
                    let response = try await toolService.search(
                        endpoint: endpointProvider(),
                        query: context.query,
                        limit: 5
                    )
                    var updatedContext = context
                    updatedContext.searchResponse = response
                    updatedContext.searchText = response.text
                    return PipelineStepExecution(
                        updatedContext: updatedContext,
                        outputPreview: """
                        count: \(response.count)
                        text: \(PipelineRunner.previewText(response.text))
                        """
                    )
                }
            ),
            PipelineStep(
                id: "summarize",
                title: "Summarize",
                toolName: "summarize",
                makeInputPreview: { context in
                    """
                    max_sentences: 3
                    text: \(PipelineRunner.previewText(context.searchText))
                    """
                },
                execute: { context in
                    guard let searchText = context.searchText, !searchText.isEmpty else {
                        throw PipelineRunnerError.missingSearchText
                    }

                    let response = try await toolService.summarize(
                        endpoint: endpointProvider(),
                        text: searchText,
                        maxSentences: 3
                    )
                    var updatedContext = context
                    updatedContext.summaryResponse = response
                    updatedContext.summaryText = response.summary
                    return PipelineStepExecution(
                        updatedContext: updatedContext,
                        outputPreview: """
                        summary: \(PipelineRunner.previewText(response.summary))
                        usedSentences: \(response.usedSentences)
                        """
                    )
                }
            ),
            PipelineStep(
                id: "save_to_file",
                title: "Save To File",
                toolName: "save_to_file",
                makeInputPreview: { context in
                    let filename = context.generatedFilename ?? PipelineRunner.makeFilename(from: context.query)
                    return """
                    filename: \(filename)
                    content: \(PipelineRunner.previewText(context.summaryText))
                    """
                },
                execute: { context in
                    guard let summaryText = context.summaryText, !summaryText.isEmpty else {
                        throw PipelineRunnerError.missingSummaryText
                    }

                    let filename = PipelineRunner.makeFilename(from: context.query)
                    let response = try await toolService.saveToFile(
                        endpoint: endpointProvider(),
                        filename: filename,
                        content: summaryText
                    )
                    var updatedContext = context
                    updatedContext.generatedFilename = filename
                    updatedContext.saveResponse = response
                    updatedContext.savedFilePath = response.path
                    updatedContext.bytesWritten = response.bytesWritten
                    return PipelineStepExecution(
                        updatedContext: updatedContext,
                        outputPreview: """
                        path: \(response.path)
                        bytesWritten: \(response.bytesWritten)
                        """
                    )
                }
            )
        ]
    }

    func initialLogs() -> [PipelineExecutionLogItem] {
        steps.map {
            PipelineExecutionLogItem(
                id: $0.id,
                title: $0.title,
                toolName: $0.toolName,
                status: .pending,
                inputPreview: "",
                outputPreview: "",
                errorMessage: nil
            )
        }
    }

    func run(
        query: String,
        progress: ProgressHandler? = nil
    ) async throws -> PipelineRunResult {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            throw PipelineRunnerError.emptyQuery
        }

        var context = PipelineContext(query: trimmedQuery)
        var logs = initialLogs()
        if let progress {
            await progress(logs, context)
        }

        for index in steps.indices {
            let step = steps[index]
            logs[index].status = .running
            logs[index].inputPreview = step.makeInputPreview(context)
            if let progress {
                await progress(logs, context)
            }

            do {
                let execution = try await step.execute(context)
                context = execution.updatedContext
                logs[index].status = .success
                logs[index].outputPreview = execution.outputPreview
                if let progress {
                    await progress(logs, context)
                }
            } catch {
                logs[index].status = .failed
                logs[index].errorMessage = error.localizedDescription
                if let progress {
                    await progress(logs, context)
                }
                throw error
            }
        }

        return PipelineRunResult(context: context, logs: logs)
    }

    private static func makeFilename(from query: String) -> String {
        let allowedCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        let components = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let baseName = components.joined(separator: "_")
        let sanitized = baseName.unicodeScalars.filter { allowedCharacters.contains($0) }
        let filename = String(String.UnicodeScalarView(sanitized))
        return (filename.isEmpty ? "pipeline" : filename) + "_summary.txt"
    }

    private static func previewText(_ text: String?, limit: Int = 180) -> String {
        guard let text, !text.isEmpty else {
            return "—"
        }

        let normalized = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard normalized.count > limit else {
            return normalized
        }

        let endIndex = normalized.index(normalized.startIndex, offsetBy: limit)
        return String(normalized[..<endIndex]) + "..."
    }
}
