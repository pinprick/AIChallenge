import SwiftUI

struct PromptAssemblyInspectorView: View {
    let assembled: AssembledPrompt
    let wmMode: WorkingMemoryMode
    let ltMode: LongTermMemoryMode

    var body: some View {
        List {
            Section("Modes") {
                row("WM mode", wmMode.title)
                row("LT mode", ltMode.title)
                row("Token estimate", "\(assembled.totalTokenEstimate) (approximate)")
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

