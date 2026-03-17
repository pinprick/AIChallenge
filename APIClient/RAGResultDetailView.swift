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

            Section("Content") {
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
