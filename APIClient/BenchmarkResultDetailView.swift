import SwiftUI
import UIKit

struct BenchmarkResultDetailView: View {
    let result: BenchmarkResult

    private var modelTitle: String {
        OpenAIModel(rawValue: result.model)?.displayName ?? result.model
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(modelTitle)
                    .font(.title3.weight(.semibold))

                VStack(alignment: .leading, spacing: 10) {
                    Text("Metrics")
                        .font(.headline)

                    metricRow(label: "Model", value: result.model)
                    metricRow(label: "Latency", value: "\(result.latencyMs) ms")
                    metricRow(label: "Input tokens", value: "\(result.inputTokens)")
                    metricRow(label: "Output tokens", value: "\(result.outputTokens)")
                    metricRow(label: "Total tokens", value: "\(result.totalTokens)")
                    metricRow(label: "Cost", value: String(format: "$%.6f", result.costUSD))
                    metricRow(label: "Speed", value: String(format: "%.2f tok/s", result.tokensPerSecond))
                }
                .padding()
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 8) {
                    Text("Response")
                        .font(.headline)

                    Text(result.text)
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding()
        }
        .navigationTitle("Result: \(modelTitle)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Copy") {
                    UIPasteboard.general.string = result.text
                }
            }
        }
    }

    @ViewBuilder
    private func metricRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.body.monospacedDigit())
        }
    }
}

struct BenchmarkResultDetailView_Previews: PreviewProvider {
    static var previews: some View {
        NavigationStack {
            BenchmarkResultDetailView(
                result: BenchmarkResult(
                    model: "gpt-5.2",
                    latencyMs: 1234,
                    inputTokens: 120,
                    outputTokens: 250,
                    totalTokens: 370,
                    costUSD: 0.0037,
                    tokensPerSecond: 22.5,
                    text: "Full model response text goes here."
                )
            )
        }
    }
}
