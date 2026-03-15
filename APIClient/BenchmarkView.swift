import SwiftUI

struct BenchmarkView: View {
    @State private var prompt: String = ""
    @State private var results: [BenchmarkResult] = []
    @State private var isRunning: Bool = false

    private let runner = BenchmarkRunner()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Prompt")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextEditor(text: $prompt)
                        .frame(minHeight: 100, maxHeight: 160)
                        .padding(8)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Button {
                    Task {
                        await runBenchmark()
                    }
                } label: {
                    HStack {
                        Spacer()
                        Text("Run benchmark")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRunning || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if isRunning {
                    ProgressView("Running benchmark...")
                }

                if !results.isEmpty {
                    comparisonTable
                }
            }
            .padding()
        }
        .navigationTitle("Benchmark")
    }

    private var comparisonTable: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Results")
                .font(.headline)

            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        tableHeader("Model", width: 110)
                        tableHeader("Time ms", width: 80)
                        tableHeader("Tokens", width: 170)
                        tableHeader("Cost", width: 90)
                        tableHeader("tok/s", width: 90)
                    }

                    ForEach(results) { result in
                        NavigationLink {
                            BenchmarkResultDetailView(result: result)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 12) {
                                    tableCell(result.model, width: 110)
                                    tableCell("\(result.latencyMs)", width: 80)
                                    tableCell("\(result.inputTokens)/\(result.outputTokens)/\(result.totalTokens)", width: 170)
                                    tableCell(String(format: "$%.6f", result.costUSD), width: 90)
                                    tableCell(String(format: "%.2f", result.tokensPerSecond), width: 90)
                                }

                                Text(previewText(for: result.text))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .padding(.leading, 2)
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 6)
                        .overlay(alignment: .bottom) {
                            Divider()
                        }
                    }
                }
            }

            Text("Tokens shown as input/output/total")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func tableHeader(_ title: String, width: CGFloat) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: width, alignment: .leading)
    }

    private func tableCell(_ value: String, width: CGFloat) -> some View {
        Text(value)
            .font(.subheadline.monospacedDigit())
            .frame(width: width, alignment: .leading)
    }

    private func runBenchmark() async {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isRunning = true
        results = []
        results = await runner.run(prompt: trimmed)
        isRunning = false
    }

    private func previewText(for text: String) -> String {
        let firstLine = text
            .components(separatedBy: .newlines)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard firstLine.count > 120 else { return firstLine }
        let index = firstLine.index(firstLine.startIndex, offsetBy: 120)
        return String(firstLine[..<index]) + "..."
    }
}

struct BenchmarkView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            BenchmarkView()
        }
    }
}
