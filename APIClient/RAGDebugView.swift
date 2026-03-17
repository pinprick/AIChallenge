import SwiftUI

@MainActor
final class RAGDebugViewModel: ObservableObject {
    enum SectionStatus {
        case idle
        case loading
        case success
        case failure
    }

    enum SearchStrategyOption: String, CaseIterable, Identifiable {
        case auto
        case fixed
        case structured

        var id: String { rawValue }

        var title: String {
            switch self {
            case .auto:
                return "Auto"
            case .fixed:
                return "Fixed"
            case .structured:
                return "Structured"
            }
        }

        var strategy: RAGStrategy? {
            switch self {
            case .auto:
                return nil
            case .fixed:
                return .fixed
            case .structured:
                return .structured
            }
        }
    }

    @Published var healthStatus: SectionStatus = .idle
    @Published var healthResponse: RAGHealthResponse?
    @Published var healthError: String?

    @Published var buildStatus: SectionStatus = .idle
    @Published var buildStrategy: RAGStrategy = .fixed
    @Published var buildResponse: RAGBuildIndexResponse?
    @Published var buildError: String?

    @Published var compareStatus: SectionStatus = .idle
    @Published var compareResponse: RAGCompareResponse?
    @Published var compareError: String?

    @Published var searchQuery: String = ""
    @Published var searchStrategy: SearchStrategyOption = .auto
    @Published var searchTopK: Int = AppSettings.ragDefaultTopK()
    @Published var searchStatus: SectionStatus = .idle
    @Published var searchResults: [RAGSearchResult] = []
    @Published var searchError: String?

    private let service: any RAGServicing

    init(service: any RAGServicing = RAGService()) {
        self.service = service
        if let strategy = AppSettings.ragDefaultStrategy() {
            self.searchStrategy = strategy == .fixed ? .fixed : .structured
        }
    }

    func checkHealth() async {
        healthStatus = .loading
        healthError = nil
        do {
            healthResponse = try await service.health()
            healthStatus = .success
        } catch {
            healthError = userMessage(for: error)
            healthStatus = .failure
        }
    }

    func buildIndex() async {
        buildStatus = .loading
        buildError = nil
        do {
            buildResponse = try await service.buildIndex(strategy: buildStrategy)
            buildStatus = .success
        } catch {
            buildError = userMessage(for: error)
            buildStatus = .failure
        }
    }

    func compareStrategies() async {
        compareStatus = .loading
        compareError = nil
        do {
            compareResponse = try await service.compare()
            compareStatus = .success
        } catch {
            compareError = userMessage(for: error)
            compareStatus = .failure
        }
    }

    func search() async {
        searchStatus = .loading
        searchError = nil
        do {
            let response = try await service.search(
                request: RAGSearchRequest(
                    query: searchQuery,
                    topK: searchTopK,
                    strategy: searchStrategy.strategy
                )
            )
            searchResults = response.results
            searchStatus = .success
        } catch {
            searchError = userMessage(for: error)
            searchResults = []
            searchStatus = .failure
        }
    }

    private func userMessage(for error: Error) -> String {
        if let error = error as? LocalizedError,
           let description = error.errorDescription,
           !description.isEmpty {
            return description
        }
        return error.localizedDescription
    }
}

struct RAGDebugView: View {
    @StateObject private var viewModel: RAGDebugViewModel

    init(service: any RAGServicing = RAGService()) {
        _viewModel = StateObject(wrappedValue: RAGDebugViewModel(service: service))
    }

    var body: some View {
        List {
            serviceConfigurationSection
            healthSection
            buildIndexSection
            compareSection
            searchSection
            searchResultsSection
        }
        .navigationTitle("RAG Debug")
    }

    private var serviceConfigurationSection: some View {
        Section("Service Configuration") {
            configRow("Base URL", value: AppSettings.ragBaseURL())
            configRow("Default topK", value: "\(AppSettings.ragDefaultTopK())")
            configRow("Default strategy", value: AppSettings.ragDefaultStrategy()?.title ?? "Auto")
        }
    }

    private var healthSection: some View {
        Section("Health") {
            Button {
                Task { await viewModel.checkHealth() }
            } label: {
                HStack {
                    Text("Check Health")
                    Spacer()
                    if viewModel.healthStatus == .loading {
                        ProgressView()
                    }
                }
            }
            .disabled(viewModel.healthStatus == .loading)

            statusRow(
                status: viewModel.healthStatus,
                successText: "Service is reachable",
                failureText: viewModel.healthError
            )

            if let response = viewModel.healthResponse {
                Text(response.prettyPrinted)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
    }

    private var buildIndexSection: some View {
        Section("Build Index") {
            Picker("Strategy", selection: $viewModel.buildStrategy) {
                ForEach(RAGStrategy.allCases) { strategy in
                    Text(strategy.title).tag(strategy)
                }
            }
            .pickerStyle(.segmented)

            Button {
                Task { await viewModel.buildIndex() }
            } label: {
                HStack {
                    Text("Build Index")
                    Spacer()
                    if viewModel.buildStatus == .loading {
                        ProgressView()
                    }
                }
            }
            .disabled(viewModel.buildStatus == .loading)

            statusRow(
                status: viewModel.buildStatus,
                successText: "Index build completed",
                failureText: viewModel.buildError
            )

            if let response = viewModel.buildResponse {
                statsCard(
                    title: "Last Build",
                    subtitle: [
                        response.status.map { "Status: \($0)" },
                        response.strategy.map { "Strategy: \($0)" }
                    ].compactMap { $0 },
                    stats: response.stats
                )

                Text(response.prettyPrinted)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
    }

    private var compareSection: some View {
        Section("Compare Strategies") {
            Button {
                Task { await viewModel.compareStrategies() }
            } label: {
                HStack {
                    Text("Compare Strategies")
                    Spacer()
                    if viewModel.compareStatus == .loading {
                        ProgressView()
                    }
                }
            }
            .disabled(viewModel.compareStatus == .loading)

            statusRow(
                status: viewModel.compareStatus,
                successText: "Comparison loaded",
                failureText: viewModel.compareError
            )

            if let response = viewModel.compareResponse {
                statsCard(title: "Fixed", subtitle: [], stats: response.fixed)
                statsCard(title: "Structured", subtitle: [], stats: response.structured)
            }
        }
    }

    private var searchSection: some View {
        Section("Search") {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Query", text: $viewModel.searchQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit {
                        guard canSearch else { return }
                        Task { await viewModel.search() }
                    }

                Picker("Strategy", selection: $viewModel.searchStrategy) {
                    ForEach(RAGDebugViewModel.SearchStrategyOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)

                Stepper("Top K: \(viewModel.searchTopK)", value: $viewModel.searchTopK, in: 1...50)

                Button {
                    Task { await viewModel.search() }
                } label: {
                    HStack {
                        Text("Search")
                        Spacer()
                        if viewModel.searchStatus == .loading {
                            ProgressView()
                        }
                    }
                }
                .disabled(!canSearch || viewModel.searchStatus == .loading)
            }

            if viewModel.searchStatus == .success {
                Text("Results: \(viewModel.searchResults.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if let error = viewModel.searchError {
                statusRow(status: .failure, successText: "", failureText: error)
            }
        }
    }

    private var searchResultsSection: some View {
        Section("Search Results") {
            if viewModel.searchStatus == .loading && viewModel.searchResults.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            } else if viewModel.searchResults.isEmpty {
                Text("No search results yet. Run a query to inspect retrieved chunks.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.searchResults) { result in
                    NavigationLink {
                        RAGResultDetailView(result: result)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                Text(result.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : result.title)
                                    .font(.headline)
                                Spacer()
                                Text(String(format: "%.4f", result.score))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            if !result.section.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(result.section)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }

                            Text("\(result.source) • \(result.strategy.title)")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Text(result.text)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                                .lineLimit(4)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }

    private var canSearch: Bool {
        !viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func configRow(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "—" : value)
                .textSelection(.enabled)
        }
    }

    private func statusRow(status: RAGDebugViewModel.SectionStatus, successText: String, failureText: String?) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor(status))
                .frame(width: 10, height: 10)
            Text(statusText(status, successText: successText, failureText: failureText))
                .font(.footnote)
                .foregroundStyle(status == .failure ? .red : .secondary)
        }
    }

    private func statusColor(_ status: RAGDebugViewModel.SectionStatus) -> Color {
        switch status {
        case .idle:
            return .gray
        case .loading:
            return .orange
        case .success:
            return .green
        case .failure:
            return .red
        }
    }

    private func statusText(_ status: RAGDebugViewModel.SectionStatus, successText: String, failureText: String?) -> String {
        switch status {
        case .idle:
            return "Idle"
        case .loading:
            return "Loading..."
        case .success:
            return successText
        case .failure:
            return failureText ?? "Request failed"
        }
    }

    private func statsCard(title: String, subtitle: [String], stats: RAGChunkStats?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)

            ForEach(subtitle, id: \.self) { line in
                Text(line)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let stats {
                statRow("chunks_count", value: stats.chunksCount.map(String.init) ?? "—")
                statRow("avg_chunk_chars", value: stats.avgChunkChars.map { String(format: "%.2f", $0) } ?? "—")
                statRow("min_chunk_chars", value: stats.minChunkChars.map(String.init) ?? "—")
                statRow("max_chunk_chars", value: stats.maxChunkChars.map(String.init) ?? "—")
            } else {
                Text("No typed stats in response.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func statRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.monospacedDigit())
        }
    }
}
