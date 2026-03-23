import SwiftUI

struct RAGResultDetailView: View {
    let result: RAGSearchResult

    var body: some View {
        List {
            Section("Metadata") {
                metadataRow("Title", value: result.title)
                metadataRow("Section", value: result.section)
                metadataRow("Source", value: result.source)
                metadataRow("Chunk ID", value: result.chunkID)
                metadataRow("Strategy", value: result.strategy.title)
                metadataRow("Score", value: String(format: "%.4f", result.score))
            }

            if result.strategy == .structured {
                Section("Hierarchy") {
                    metadataRow("Node kind", value: result.nodeKind ?? "")
                    metadataRow("Root document", value: result.rootDocumentID ?? "")
                    metadataRow("Parent node", value: result.parentID ?? "")
                    metadataRow("Node ID", value: result.nodeID ?? "")
                    metadataRow("Matched child", value: result.matchedChunkID ?? result.chunkID)
                    metadataRow("Expansion", value: result.expansionMode ?? "")
                }

                if let matchedChunkText = result.matchedChunkText,
                   !matchedChunkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section("Matched Child Chunk") {
                        Text(matchedChunkText)
                            .textSelection(.enabled)
                            .font(.body)
                    }
                }
            }

            Section(result.strategy == .structured ? "Expanded Context" : "Content") {
                Text(result.text)
                    .textSelection(.enabled)
                    .font(.body)
            }
        }
        .navigationTitle("RAG Result")
    }

    private func metadataRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}
