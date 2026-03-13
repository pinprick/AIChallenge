import SwiftUI

struct PipelineDemoView: View {
    @StateObject private var viewModel: PipelineDemoViewModel

    @MainActor
    init() {
        _viewModel = StateObject(wrappedValue: PipelineDemoViewModel())
    }

    init(viewModel: PipelineDemoViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        Form {
            Section("MCP Endpoint") {
                Text(viewModel.endpoint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Section("Query") {
                TextField("Swift structured concurrency", text: $viewModel.queryText, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .lineLimit(2...4)
            }

            Section {
                Button {
                    Task { await viewModel.runPipeline() }
                } label: {
                    HStack {
                        Spacer()
                        if viewModel.isRunning {
                            ProgressView()
                                .padding(.trailing, 8)
                        }
                        Text("Run Pipeline")
                        Spacer()
                    }
                }
                .disabled(viewModel.isRunning || viewModel.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Section("Status") {
                Text(viewModel.statusText)
                    .foregroundStyle(statusColor)

                if let currentStepTitle = viewModel.currentStepTitle {
                    Text("Current step: \(currentStepTitle)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Pipeline Steps") {
                ForEach(viewModel.executionLogs) { item in
                    PipelineLogCard(item: item)
                }
            }

            if let context = viewModel.context {
                Section("Intermediate Results") {
                    intermediateRow("Search text", value: context.searchText)
                    intermediateRow("Summary text", value: context.summaryText)
                    intermediateRow("Generated filename", value: context.generatedFilename)
                }
            }

            if let summary = viewModel.finalSummaryText ?? viewModel.context?.summaryResponse?.summary,
               let savedPath = viewModel.finalSavedPath {
                Section("Final Result") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Summary")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(summary)
                            .textSelection(.enabled)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Saved path")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(savedPath)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                    }

                    HStack {
                        Text("Bytes written")
                        Spacer()
                        Text(viewModel.finalBytesWritten.map(String.init) ?? "—")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("MCP Pipeline Demo")
    }

    private var statusColor: Color {
        switch viewModel.screenState {
        case .idle:
            return .secondary
        case .running:
            return .primary
        case .success:
            return .green
        case .failure:
            return .red
        }
    }

    @ViewBuilder
    private func intermediateRow(_ title: String, value: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Text(value?.isEmpty == false ? value! : "—")
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }
}

private struct PipelineLogCard: View {
    let item: PipelineExecutionLogItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.headline)
                    Text(item.toolName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(item.status.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(statusBackground)
                    .clipShape(Capsule())
            }

            previewBlock("Input", text: item.inputPreview)
            previewBlock("Output", text: item.outputPreview)

            if let errorMessage = item.errorMessage, !errorMessage.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Error")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var statusBackground: Color {
        switch item.status {
        case .pending:
            return .gray.opacity(0.18)
        case .running:
            return .blue.opacity(0.18)
        case .success:
            return .green.opacity(0.18)
        case .failed:
            return .red.opacity(0.18)
        }
    }

    @ViewBuilder
    private func previewBlock(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(text.isEmpty ? "—" : text)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
        }
    }
}
