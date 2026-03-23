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

    enum RetrievalModePreset: String, CaseIterable, Identifiable {
        case baseline
        case filterOnly
        case rewriteAndFilter

        var id: String { rawValue }

        var title: String {
            switch self {
            case .baseline:
                return "Baseline"
            case .filterOnly:
                return "Filter Only"
            case .rewriteAndFilter:
                return "Rewrite + Filter"
            }
        }
    }

    @Published var healthStatus: SectionStatus = .idle
    @Published var healthResponse: RAGHealthResponse?
    @Published var healthError: String?

    @Published var buildStatus: SectionStatus = .idle
    @Published var buildStrategy: RAGStrategy = .fixed
    @Published var fixedBuildChunkSize: Int = AppSettings.ragFixedBuildChunkSize()
    @Published var fixedBuildOverlap: Int = AppSettings.ragFixedBuildOverlap()
    @Published var structuredBuildChunkSize: Int = AppSettings.ragStructuredBuildChunkSize()
    @Published var structuredBuildOverlap: Int = AppSettings.ragStructuredBuildOverlap()
    @Published var buildResponse: RAGBuildIndexResponse?
    @Published var buildError: String?

    @Published var compareStatus: SectionStatus = .idle
    @Published var compareResponse: RAGCompareResponse?
    @Published var compareError: String?

    @Published var searchQuery: String = ""
    @Published var searchStrategy: SearchStrategyOption = .auto
    @Published var searchTopK: Int = AppSettings.ragDefaultTopK()
    @Published var rewriteMode: ChatRAGRewriteMode = .off
    @Published var useRelevanceFilter: Bool = false
    @Published var topKBeforeFilter: Int = AppSettings.ragTopKBeforeFilter()
    @Published var topKAfterFilter: Int = AppSettings.ragTopKAfterFilter()
    @Published var similarityThreshold: Double = AppSettings.ragSimilarityThreshold()
    @Published var searchPreset: RetrievalModePreset = .baseline
    @Published var isAdvancedExpanded: Bool = false
    @Published var searchStatus: SectionStatus = .idle
    @Published var searchResponse: RAGSearchResponse?
    @Published var searchDebugSnapshot: ChatRAGDebugSnapshot?
    @Published var searchResults: [RAGSearchResult] = []
    @Published var searchError: String?

    @Published var compareRetrievalQuery: String = ""
    @Published var compareRetrievalStatus: SectionStatus = .idle
    @Published var compareRetrievalResponse: CompareRetrievalResponse?
    @Published var compareRetrievalError: String?
    @Published var isCompareRetrievalAvailable: Bool?

    private let service: any RAGServicing
    private let keychain: KeychainManaging
    private let rewriteService: RAGQueryRewriteService
    private let groundedAnswerService: RAGGroundedAnswerService

    init(
        service: any RAGServicing = RAGService(),
        keychain: KeychainManaging = KeychainManager(),
        rewriteService: RAGQueryRewriteService = RAGQueryRewriteService(),
        groundedAnswerService: RAGGroundedAnswerService = RAGGroundedAnswerService(client: OpenAIClient())
    ) {
        self.service = service
        self.keychain = keychain
        self.rewriteService = rewriteService
        self.groundedAnswerService = groundedAnswerService
        if let strategy = AppSettings.ragDefaultStrategy() {
            self.searchStrategy = strategy == .fixed ? .fixed : .structured
        }
    }

    func applyPreset(_ preset: RetrievalModePreset) {
        searchPreset = preset
        switch preset {
        case .baseline:
            rewriteMode = .off
            useRelevanceFilter = false
        case .filterOnly:
            rewriteMode = .off
            useRelevanceFilter = true
        case .rewriteAndFilter:
            rewriteMode = .server
            useRelevanceFilter = true
        }
    }

    func persistAdvancedSettings() {
        AppSettings.setRAGTopKBeforeFilter(topKBeforeFilter)
        AppSettings.setRAGTopKAfterFilter(topKAfterFilter)
        AppSettings.setRAGSimilarityThreshold(similarityThreshold)
    }

    func persistBuildSettings() {
        AppSettings.setRAGFixedBuildChunkSize(fixedBuildChunkSize)
        AppSettings.setRAGFixedBuildOverlap(fixedBuildOverlap)
        AppSettings.setRAGStructuredBuildChunkSize(structuredBuildChunkSize)
        AppSettings.setRAGStructuredBuildOverlap(structuredBuildOverlap)
    }

    var currentBuildChunkSize: Int {
        buildStrategy == .fixed ? fixedBuildChunkSize : structuredBuildChunkSize
    }

    var currentBuildOverlap: Int {
        buildStrategy == .fixed ? fixedBuildOverlap : structuredBuildOverlap
    }

    var buildChunkSizeBinding: Binding<Int> {
        Binding(
            get: { self.currentBuildChunkSize },
            set: { newValue in
                if self.buildStrategy == .fixed {
                    self.fixedBuildChunkSize = newValue
                } else {
                    self.structuredBuildChunkSize = newValue
                }
            }
        )
    }

    var buildOverlapBinding: Binding<Int> {
        Binding(
            get: { self.currentBuildOverlap },
            set: { newValue in
                if self.buildStrategy == .fixed {
                    self.fixedBuildOverlap = newValue
                } else {
                    self.structuredBuildOverlap = newValue
                }
            }
        )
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
            persistBuildSettings()
            buildResponse = try await service.buildIndex(
                strategy: buildStrategy,
                chunkSize: currentBuildChunkSize,
                overlap: currentBuildOverlap
            )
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
        persistAdvancedSettings()
        let resolution = await resolveRewrite(for: searchQuery)

        do {
            let response = try await service.search(request: makeSearchRequest(query: resolution.retrievalQuery, rewriteMode: resolution.rewriteMode))
            let grounded = await synthesizeGroundedAnswer(for: response, originalQuery: searchQuery)
            searchResponse = response
            searchDebugSnapshot = ChatRAGDebugSnapshot(
                originalQuery: searchQuery,
                retrievalQuery: effectiveRetrievalQuery(response: response, resolution: resolution, originalQuery: searchQuery),
                rewriteMode: resolution.rewriteMode,
                rewrittenQuery: effectiveRewrittenQuery(response: response, resolution: resolution),
                rewriteSource: effectiveRewriteSource(resolution: resolution),
                rewriteFailed: resolution.rewriteFailed,
                rewriteErrorDescription: resolution.rewriteErrorDescription,
                retrieval: response.retrieval,
                resultCount: response.results.count,
                results: response.results,
                answer: grounded.answer,
                sources: grounded.sources,
                quotes: grounded.quotes,
                isInsufficientContext: response.isInsufficientContext,
                groundingValidationIssues: grounded.validationIssues
            )
            searchResults = response.results
            searchStatus = .success
        } catch {
            searchResponse = nil
            searchDebugSnapshot = ChatRAGDebugSnapshot(
                originalQuery: searchQuery,
                retrievalQuery: resolution.retrievalQuery,
                rewriteMode: resolution.rewriteMode,
                rewrittenQuery: resolution.rewrittenQuery,
                rewriteSource: resolution.rewriteSource,
                rewriteFailed: resolution.rewriteFailed,
                rewriteErrorDescription: resolution.rewriteErrorDescription,
                retrieval: nil,
                resultCount: 0,
                results: []
            )
            searchResults = []
            searchError = userMessage(for: error)
            searchStatus = .failure
        }
    }

    private func synthesizeGroundedAnswer(
        for response: RAGSearchResponse,
        originalQuery: String
    ) async -> RAGGroundedAnswerResult {
        if response.isInsufficientContext || response.results.isEmpty {
            return await groundedAnswerService.synthesize(
                query: originalQuery,
                response: response,
                apiKey: ""
            )
        }

        guard let apiKey = keychain.readKey()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            return RAGGroundedAnswerResult(
                answer: RAGGroundedAnswerService.invalidGroundingAnswer,
                sources: response.sources,
                quotes: response.quotes,
                isInsufficientContext: false,
                validationIssues: ["Missing API key for grounded answer synthesis."],
                fallbackReason: "missing_api_key"
            )
        }

        return await groundedAnswerService.synthesize(
            query: originalQuery,
            response: response,
            apiKey: apiKey
        )
    }

    func compareRetrievalModes() async {
        compareRetrievalStatus = .loading
        compareRetrievalError = nil
        persistAdvancedSettings()

        do {
            let response = try await service.compareRetrievalModes(
                request: CompareRetrievalRequest(
                    query: compareRetrievalQuery,
                    topK: searchTopK,
                    strategy: searchStrategy.strategy,
                    topKBeforeFilter: topKBeforeFilter,
                    topKAfterFilter: topKAfterFilter,
                    similarityThreshold: similarityThreshold
                )
            )
            compareRetrievalResponse = response
            isCompareRetrievalAvailable = response != nil
            compareRetrievalStatus = response == nil ? .idle : .success
            if response == nil {
                compareRetrievalError = "This server does not expose retrieval mode comparison."
            }
        } catch {
            compareRetrievalResponse = nil
            compareRetrievalError = userMessage(for: error)
            compareRetrievalStatus = .failure
        }
    }

    private func makeSearchRequest(query: String, rewriteMode: ChatRAGRewriteMode) -> RAGSearchRequest {
        RAGSearchRequest(
            query: query,
            topK: searchTopK,
            strategy: searchStrategy.strategy,
            useQueryRewrite: rewriteMode == .server,
            useRelevanceFilter: useRelevanceFilter,
            topKBeforeFilter: topKBeforeFilter,
            topKAfterFilter: topKAfterFilter,
            similarityThreshold: similarityThreshold
        )
    }

    private struct RewriteResolution {
        let rewriteMode: ChatRAGRewriteMode
        let rewriteSource: ChatRAGRewriteSource
        let retrievalQuery: String
        let rewrittenQuery: String?
        let rewriteFailed: Bool
        let rewriteErrorDescription: String?
    }

    private func resolveRewrite(for originalQuery: String) async -> RewriteResolution {
        switch rewriteMode {
        case .off:
            return RewriteResolution(
                rewriteMode: .off,
                rewriteSource: .none,
                retrievalQuery: originalQuery,
                rewrittenQuery: nil,
                rewriteFailed: false,
                rewriteErrorDescription: nil
            )
        case .server:
            return RewriteResolution(
                rewriteMode: .server,
                rewriteSource: .server,
                retrievalQuery: originalQuery,
                rewrittenQuery: nil,
                rewriteFailed: false,
                rewriteErrorDescription: nil
            )
        case .clientLLM:
            guard let apiKey = keychain.readKey()?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !apiKey.isEmpty else {
                return RewriteResolution(
                    rewriteMode: .clientLLM,
                    rewriteSource: .none,
                    retrievalQuery: originalQuery,
                    rewrittenQuery: nil,
                    rewriteFailed: true,
                    rewriteErrorDescription: OpenAIClientError.missingAPIKey.userMessage
                )
            }

            let modelName = (OpenAIModel(rawValue: UserDefaults.standard.string(forKey: AISettingsKeys.model) ?? "") ?? .gpt52).rawValue
            do {
                let rewrittenQuery = try await rewriteService.rewrite(
                    query: originalQuery,
                    apiKey: apiKey,
                    model: modelName
                )
                return RewriteResolution(
                    rewriteMode: .clientLLM,
                    rewriteSource: .clientLLM,
                    retrievalQuery: rewrittenQuery,
                    rewrittenQuery: rewrittenQuery,
                    rewriteFailed: false,
                    rewriteErrorDescription: nil
                )
            } catch {
                return RewriteResolution(
                    rewriteMode: .clientLLM,
                    rewriteSource: .none,
                    retrievalQuery: originalQuery,
                    rewrittenQuery: nil,
                    rewriteFailed: true,
                    rewriteErrorDescription: userMessage(for: error)
                )
            }
        }
    }

    private func effectiveRewrittenQuery(response: RAGSearchResponse, resolution: RewriteResolution) -> String? {
        switch resolution.rewriteMode {
        case .off:
            return nil
        case .server:
            return response.rewrittenQuery
        case .clientLLM:
            return resolution.rewrittenQuery
        }
    }

    private func effectiveRetrievalQuery(
        response: RAGSearchResponse,
        resolution: RewriteResolution,
        originalQuery: String
    ) -> String {
        switch resolution.rewriteMode {
        case .off:
            return originalQuery
        case .server:
            return response.rewrittenQuery ?? originalQuery
        case .clientLLM:
            return resolution.retrievalQuery
        }
    }

    private func effectiveRewriteSource(resolution: RewriteResolution) -> ChatRAGRewriteSource {
        switch resolution.rewriteMode {
        case .off:
            return .none
        case .server:
            return .server
        case .clientLLM:
            return resolution.rewrittenQuery == nil ? .none : .clientLLM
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

    init(
        service: any RAGServicing = RAGService(),
        openAIClient: OpenAIClient = OpenAIClient(),
        keychain: KeychainManaging = KeychainManager()
    ) {
        _viewModel = StateObject(
            wrappedValue: RAGDebugViewModel(
                service: service,
                keychain: keychain,
                rewriteService: RAGQueryRewriteService(client: openAIClient),
                groundedAnswerService: RAGGroundedAnswerService(client: openAIClient)
            )
        )
    }

    var body: some View {
        List {
            serviceConfigurationSection
            healthSection
            buildIndexSection
            compareChunkingSection
            exampleQueriesSection
            searchSection
            searchDebugSection
            searchResultsSection
            compareRetrievalModesSection
        }
        .navigationTitle("RAG Debug")
        .onChange(of: viewModel.searchPreset) { _, preset in
            viewModel.applyPreset(preset)
        }
        .onChange(of: viewModel.searchQuery) { _, query in
            if viewModel.compareRetrievalQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                viewModel.compareRetrievalQuery = query
            }
        }
        .onChange(of: viewModel.topKBeforeFilter) { _, _ in
            viewModel.persistAdvancedSettings()
        }
        .onChange(of: viewModel.topKAfterFilter) { _, _ in
            viewModel.persistAdvancedSettings()
        }
        .onChange(of: viewModel.similarityThreshold) { _, _ in
            viewModel.persistAdvancedSettings()
        }
    }

    private var serviceConfigurationSection: some View {
        Section("Service Configuration") {
            configRow("Base URL", value: AppSettings.ragBaseURL())
            configRow("Default topK", value: "\(AppSettings.ragDefaultTopK())")
            configRow("Default strategy", value: AppSettings.ragDefaultStrategy()?.title ?? "Auto")
            configRow("Default topK before filter", value: "\(AppSettings.ragTopKBeforeFilter())")
            configRow("Default topK after filter", value: "\(AppSettings.ragTopKAfterFilter())")
            configRow("Default threshold", value: String(format: "%.2f", AppSettings.ragSimilarityThreshold()))
        }
    }

    private var healthSection: some View {
        Section("Health") {
            actionButton(
                title: "Check Health",
                isLoading: viewModel.healthStatus == .loading
            ) {
                Task { await viewModel.checkHealth() }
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

            Stepper(
                viewModel.buildStrategy == .fixed
                ? "Chunk size: \(viewModel.fixedBuildChunkSize)"
                : "Section/chunk size: \(viewModel.structuredBuildChunkSize)",
                value: viewModel.buildChunkSizeBinding,
                in: 64...20_000,
                step: 32
            )

            Stepper(
                "Overlap: \(viewModel.currentBuildOverlap)",
                value: viewModel.buildOverlapBinding,
                in: 0...5_000,
                step: 8
            )

            Text(
                viewModel.buildStrategy == .fixed
                ? "Fixed uses flat chunking with the selected chunk size and overlap."
                : "Structured uses the selected section/chunk size for child chunking and the selected overlap for neighboring child chunks."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)

            actionButton(
                title: "Build Index",
                isLoading: viewModel.buildStatus == .loading
            ) {
                Task { await viewModel.buildIndex() }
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
                        response.strategy.map { "Strategy: \($0)" },
                        "Chunk size: \(viewModel.currentBuildChunkSize)",
                        "Overlap: \(viewModel.currentBuildOverlap)"
                    ].compactMap { $0 },
                    stats: response.stats
                )

                Text(response.prettyPrinted)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
    }

    private var compareChunkingSection: some View {
        Section("Compare Chunking Strategies") {
            actionButton(
                title: "Compare Strategies",
                isLoading: viewModel.compareStatus == .loading
            ) {
                Task { await viewModel.compareStrategies() }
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

    private var exampleQueriesSection: some View {
        Section("Example Queries") {
            ForEach(exampleQueries, id: \.query) { example in
                Button {
                    viewModel.searchQuery = example.query
                    if viewModel.compareRetrievalQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        viewModel.compareRetrievalQuery = example.query
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(example.query)
                            .foregroundStyle(.primary)
                        Text("\(example.category.capitalized) • \(example.expected)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var searchSection: some View {
        Section("Search") {
            VStack(alignment: .leading, spacing: 12) {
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

                Picker("Query Rewrite", selection: $viewModel.rewriteMode) {
                    ForEach(ChatRAGRewriteMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.menu)
                Toggle("Use Relevance Filter", isOn: $viewModel.useRelevanceFilter)

                DisclosureGroup("Advanced Retrieval Settings", isExpanded: $viewModel.isAdvancedExpanded) {
                    Picker("Preset", selection: $viewModel.searchPreset) {
                        ForEach(RAGDebugViewModel.RetrievalModePreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    .pickerStyle(.menu)

                    Stepper("Top K Before Filter: \(viewModel.topKBeforeFilter)", value: $viewModel.topKBeforeFilter, in: 1...100)
                    Stepper("Top K After Filter: \(viewModel.topKAfterFilter)", value: $viewModel.topKAfterFilter, in: 1...100)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Similarity Threshold")
                            Spacer()
                            Text(String(format: "%.2f", viewModel.similarityThreshold))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $viewModel.similarityThreshold, in: 0...1, step: 0.01)
                    }
                    .padding(.top, 4)
                }

                actionButton(
                    title: "Search",
                    isLoading: viewModel.searchStatus == .loading
                ) {
                    Task { await viewModel.search() }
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

    private var searchDebugSection: some View {
        Section("Search Debug") {
            if let snapshot = viewModel.searchDebugSnapshot {
                metadataRow("Original query", value: snapshot.originalQuery ?? viewModel.searchQuery)
                metadataRow("Rewrite mode", value: snapshot.rewriteMode.title)
                metadataRow("Rewrite source", value: snapshot.rewriteSource.title)
                metadataRow("Rewritten query", value: snapshot.rewrittenQuery ?? "—")
                metadataRow("Retrieval query", value: snapshot.retrievalQuery ?? "—")
                metadataRow("Rewrite failed", value: snapshot.rewriteFailed ? "Yes" : "No")
                metadataRow("Rewrite error", value: snapshot.rewriteErrorDescription ?? "—")
                metadataRow("Rewrite enabled", value: yesNo(snapshot.retrieval?.rewriteEnabled))
                metadataRow("Filter enabled", value: yesNo(snapshot.retrieval?.filterEnabled))
                metadataRow("Top K before filter", value: stringValue(snapshot.retrieval?.topKBeforeFilter))
                metadataRow("Top K after filter", value: stringValue(snapshot.retrieval?.topKAfterFilter))
                metadataRow("Similarity threshold", value: snapshot.retrieval?.similarityThreshold.map { String(format: "%.2f", $0) } ?? "—")
                metadataRow("Retrieved before filter", value: stringValue(snapshot.retrieval?.retrievedCountBeforeFilter))
                metadataRow("Retrieved after filter", value: stringValue(snapshot.retrieval?.retrievedCountAfterFilter))
                metadataRow("Insufficient context", value: snapshot.isInsufficientContext ? "Yes" : "No")
                if !snapshot.groundingValidationIssues.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Validation")
                            .font(.subheadline.weight(.semibold))
                        ForEach(snapshot.groundingValidationIssues, id: \.self) { issue in
                            Text(issue)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.top, 4)
                }
            } else {
                Text("No retrieval debug info yet. Run search against an updated server to inspect rewrite/filter behavior.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var searchResultsSection: some View {
        Section("Grounded Answer") {
            if let snapshot = viewModel.searchDebugSnapshot,
               snapshot.answer != nil || snapshot.isInsufficientContext {
                groundedAnswerCard(snapshot)
            } else {
                Text("No grounded answer yet. Run a query to inspect answer, sources, and quotes.")
                    .foregroundStyle(.secondary)
            }
        }

        Section("Retrieved Chunks") {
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
                        resultCard(result)
                    }
                }
            }
        }
    }

    private var compareRetrievalModesSection: some View {
        Section("Compare Retrieval Modes") {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Query", text: $viewModel.compareRetrievalQuery)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Text("Compares baseline, filter-only, and rewrite+filter modes when the server exposes a dedicated endpoint.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                actionButton(
                    title: "Compare Retrieval Modes",
                    isLoading: viewModel.compareRetrievalStatus == .loading
                ) {
                    Task { await viewModel.compareRetrievalModes() }
                }
                .disabled(!canCompareRetrieval || viewModel.compareRetrievalStatus == .loading)
            }

            if let supported = viewModel.isCompareRetrievalAvailable, !supported {
                Text("This server version does not provide a retrieval mode comparison endpoint.")
                    .foregroundStyle(.secondary)
            }

            if let error = viewModel.compareRetrievalError {
                statusRow(status: .failure, successText: "", failureText: error)
            } else {
                statusRow(
                    status: viewModel.compareRetrievalStatus,
                    successText: "Retrieval comparison loaded",
                    failureText: nil
                )
            }

            if let response = viewModel.compareRetrievalResponse, !response.modes.isEmpty {
                ForEach(response.modes) { mode in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(mode.label ?? prettifyMode(mode.mode))
                            .font(.headline)

                        metadataRow("Original query", value: mode.query ?? viewModel.compareRetrievalQuery)
                        metadataRow("Rewritten query", value: mode.rewrittenQuery ?? "—")
                        metadataRow("Rewrite", value: yesNo(mode.retrieval?.rewriteEnabled))
                        metadataRow("Filter", value: yesNo(mode.retrieval?.filterEnabled))
                        metadataRow("Before/After", value: "\(stringValue(mode.retrieval?.retrievedCountBeforeFilter))/\(stringValue(mode.retrieval?.retrievedCountAfterFilter))")

                        if let summary = mode.summary, !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(summary)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        if mode.results.isEmpty {
                            Text("No results returned for this mode.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(mode.results.prefix(3)) { result in
                                NavigationLink {
                                    RAGResultDetailView(result: result)
                                } label: {
                                    resultCard(result)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var canSearch: Bool {
        !viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canCompareRetrieval: Bool {
        !viewModel.compareRetrievalQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func resultCard(_ result: RAGSearchResult) -> some View {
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

            Text("\(nonEmpty(result.source)) • \(result.strategy.title)")
                .font(.caption)
                .foregroundStyle(.secondary)

            if result.strategy == .structured {
                Text(
                    "matched \(nonEmpty(result.matchedChunkID ?? result.chunkID)) • \(nonEmpty(result.expansionMode ?? "matched_chunk"))"
                )
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)

                if let rootDocumentID = result.rootDocumentID,
                   !rootDocumentID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("root \(rootDocumentID)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }

                if let parentID = result.parentID,
                   !parentID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("parent \(parentID)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }

            Text(result.text)
                .font(.footnote)
                .foregroundStyle(.primary)
                .lineLimit(4)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func groundedAnswerCard(_ snapshot: ChatRAGDebugSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(snapshot.answer ?? "—")
                .font(.body)
                .textSelection(.enabled)

            if snapshot.isInsufficientContext {
                Text("Недостаточно данных. Уточните вопрос.")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
            }

            if !snapshot.sources.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sources")
                        .font(.subheadline.weight(.semibold))
                    ForEach(snapshot.sources) { source in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.source)
                            Text("\(nonEmpty(source.section)) • \(source.chunkID)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !snapshot.quotes.isEmpty {
                DisclosureGroup("Quotes (\(snapshot.quotes.count))") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(snapshot.quotes) { quote in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(quote.chunkID)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                Text("\"\(quote.text)\"")
                                    .font(.footnote)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }

            if !snapshot.groundingValidationIssues.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Validation")
                        .font(.subheadline.weight(.semibold))
                    ForEach(snapshot.groundingValidationIssues, id: \.self) { issue in
                        Text(issue)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func actionButton(title: String, isLoading: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if isLoading {
                    ProgressView()
                }
            }
        }
    }

    private func configRow(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(nonEmpty(value))
                .textSelection(.enabled)
        }
    }

    private func metadataRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(nonEmpty(value))
                .multilineTextAlignment(.trailing)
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
                statRow("chunks_count", value: stringValue(stats.chunksCount))
                statRow("avg_chunk_chars", value: stats.avgChunkChars.map { String(format: "%.2f", $0) } ?? "—")
                statRow("min_chunk_chars", value: stringValue(stats.minChunkChars))
                statRow("max_chunk_chars", value: stringValue(stats.maxChunkChars))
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

    private func stringValue(_ value: Int?) -> String {
        value.map(String.init) ?? "—"
    }

    private func yesNo(_ value: Bool?) -> String {
        guard let value else { return "—" }
        return value ? "Yes" : "No"
    }

    private func nonEmpty(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "—" : trimmed
    }

    private func prettifyMode(_ mode: String) -> String {
        mode
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }

    private var exampleQueries: [(category: String, query: String, expected: String)] {
        [
            (
                "normal",
                "How does vector search work in this project?",
                "Good retrieval should produce grounded sources and quotes."
            ),
            (
                "normal",
                "What is structured chunking?",
                "Should cite chunks that describe section-aware chunking."
            ),
            (
                "edge",
                "How are retrieval results filtered before the final answer?",
                "Can land on a partial but still grounded answer."
            ),
            (
                "failure",
                "What is the capital of Mars colony seven?",
                "Should trigger the insufficient-context fallback."
            )
        ]
    }
}
