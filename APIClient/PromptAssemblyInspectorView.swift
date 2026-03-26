import SwiftUI

struct PromptAssemblyInspectorView: View {
    let assembled: AssembledPrompt
    let wmMode: WorkingMemoryMode
    let ltMode: LongTermMemoryMode
    let ragDebugSnapshot: ChatRAGDebugSnapshot?

    var body: some View {
        List {
            Section("Modes") {
                row("WM mode", wmMode.title)
                row("LT mode", ltMode.title)
                row("Token estimate", "\(assembled.totalTokenEstimate) (approximate)")
            }

            if let ragDebugSnapshot {
                Section("RAG Retrieval") {
                    row("Generation backend", ragDebugSnapshot.generationBackend?.title ?? "—")
                    row("Generation model", ragDebugSnapshot.generationModel ?? "—")
                    row("Original query", ragDebugSnapshot.originalQuery ?? "—")
                    row("Rewrite mode", ragDebugSnapshot.rewriteMode.title)
                    row("Rewrite source", ragDebugSnapshot.rewriteSource.title)
                    row("Rewritten query", ragDebugSnapshot.rewrittenQuery ?? "—")
                    row("Retrieval query", ragDebugSnapshot.retrievalQuery ?? "—")
                    row("Rewrite failed", ragDebugSnapshot.rewriteFailed ? "Yes" : "No")
                    row("Rewrite error", ragDebugSnapshot.rewriteErrorDescription ?? "—")
                    row("Results", "\(ragDebugSnapshot.resultCount)")
                    row("Rewrite enabled", ragDebugSnapshot.retrieval?.rewriteEnabled.map { $0 ? "Yes" : "No" } ?? "—")
                    row("Filter enabled", ragDebugSnapshot.retrieval?.filterEnabled.map { $0 ? "Yes" : "No" } ?? "—")
                    row("Top K before filter", ragDebugSnapshot.retrieval?.topKBeforeFilter.map(String.init) ?? "—")
                    row("Top K after filter", ragDebugSnapshot.retrieval?.topKAfterFilter.map(String.init) ?? "—")
                    row("Threshold", ragDebugSnapshot.retrieval?.similarityThreshold.map { String(format: "%.2f", $0) } ?? "—")
                    row("Retrieved before", ragDebugSnapshot.retrieval?.retrievedCountBeforeFilter.map(String.init) ?? "—")
                    row("Retrieved after", ragDebugSnapshot.retrieval?.retrievedCountAfterFilter.map(String.init) ?? "—")
                    row("Best score", ragDebugSnapshot.retrieval?.bestScore.map { String(format: "%.4f", $0) } ?? "—")
                    row("Insufficient threshold", ragDebugSnapshot.retrieval?.insufficiencyThreshold.map { String(format: "%.2f", $0) } ?? "—")
                    row("Insufficient context", ragDebugSnapshot.isInsufficientContext ? "Yes" : "No")
                }

                if let answer = ragDebugSnapshot.answer {
                    Section("Grounded Answer") {
                        Text(answer)
                            .textSelection(.enabled)
                    }
                }

                if !ragDebugSnapshot.sources.isEmpty {
                    Section("Grounded Sources") {
                        ForEach(ragDebugSnapshot.sources) { source in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.source)
                                Text("\(source.section.isEmpty ? "—" : source.section) • \(source.chunkID)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !ragDebugSnapshot.quotes.isEmpty {
                    Section("Grounded Quotes") {
                        ForEach(ragDebugSnapshot.quotes) { quote in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(quote.chunkID)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                Text("\"\(quote.text)\"")
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }

                if !ragDebugSnapshot.groundingValidationIssues.isEmpty {
                    Section("Grounding Validation") {
                        ForEach(ragDebugSnapshot.groundingValidationIssues, id: \.self) { issue in
                            Text(issue)
                                .foregroundStyle(.red)
                        }
                    }
                }

                if !ragDebugSnapshot.results.isEmpty {
                    Section("RAG Results") {
                        ForEach(ragDebugSnapshot.results) { result in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(result.title.isEmpty ? result.source : result.title)
                                    .font(.headline)
                                Text("\(result.section.isEmpty ? "—" : result.section) • \(String(format: "%.4f", result.score))")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                if result.strategy == .structured {
                                    Text("matched \(result.matchedChunkID ?? result.chunkID) • \(result.expansionMode ?? "matched_chunk")")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                    Text("root \(result.rootDocumentID ?? "—") • parent \(result.parentID ?? "—")")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Text(result.text)
                                    .lineLimit(6)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }

            Section("Sections") {
                ForEach(assembled.sections) { section in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(section.title).font(.headline)
                        Text("tokens: \(section.tokenEstimate)\(section.isApproximate ? " (approx)" : "")")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(section.content)
                            .lineLimit(5)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("Assembled Prompt") {
                Text(assembled.renderedText)
                    .textSelection(.enabled)
                    .font(.footnote.monospaced())
            }
        }
        .navigationTitle("Prompt Inspector")
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.body.monospacedDigit())
        }
    }
}
