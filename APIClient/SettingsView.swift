import SwiftUI

private enum RAGDefaultStrategyOption: String, CaseIterable, Identifiable {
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

struct SettingsView: View {
    @State private var apiKey: String = ""
    @State private var savedKeyMasked: String? = nil
    @State private var saveSuccessMessage: String? = nil
    @State private var selectedModelRaw: String = OpenAIModel.gpt52.rawValue
    @State private var providerKind: LLMProviderKind = .openAI
    @State private var customBaseURL: String = ""

    // LLM output control
    @State private var outputFormat: AppSettings.OutputFormat = .plainText
    @State private var maxTokensText: String = ""
    @State private var isUnlimitedTokens: Bool = true
    @State private var isStopMarkerEnabled: Bool = false
    @State private var stopMarkerText: String = ""

    @State private var instructionPreset: AppSettings.InstructionPreset = .none
    @AppStorage("app_temperature") private var temperature: Double = 0.7
    @State private var topPText: String = ""
    @State private var topKText: String = ""
    @State private var repeatPenaltyText: String = ""
    @State private var generationContextWindowText: String = ""
    @State private var tokenCounterMode: AppSettings.TokenCounterModeSetting = .remotePreflight
    @State private var overflowSendMode: AppSettings.OverflowSendModeSetting = .blockBeforeSend
    @State private var verboseLogging: Bool = false
    @State private var invariantEnforcementMode: AppSettings.InvariantEnforcementMode = .promptAndValidation
    @State private var contextCompressionEnabled: Bool = true
    @State private var keepLastN: Int = 14
    @State private var summarizeChunkSize: Int = 10
    @State private var summaryModelRaw: String = OpenAIModel.gpt41Mini.rawValue
    @State private var summaryMaxTokens: Double = 500
    @State private var contextStrategyKind: ContextStrategyKind = .slidingWindow
    @State private var contextWindowSize: Int = 14
    @State private var ragBaseURL: String = ""
    @State private var ragDefaultTopK: Int = 5
    @State private var ragDefaultStrategy: RAGDefaultStrategyOption = .auto
    @State private var ragFixedBuildChunkSize: Int = 800
    @State private var ragFixedBuildOverlap: Int = 120
    @State private var ragStructuredBuildChunkSize: Int = 1_600
    @State private var ragStructuredBuildOverlap: Int = 120
    @StateObject private var mcpViewModel = MCPOrchestratorViewModel.shared

    private let keychain: KeychainManaging = KeychainManager()

    var body: some View {
        Form {
            Section(header: Text("LLM Provider")) {
                Picker("Provider", selection: $providerKind) {
                    ForEach(LLMProviderKind.allCases) { provider in
                        Text(provider.title).tag(provider)
                    }
                }
                .pickerStyle(.segmented)

                if providerKind == .localHTTP {
                    TextField("Base URL", text: $customBaseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Text("Use either a host URL or an exact endpoint. Default local setup: http://127.0.0.1:11434 with model llama3.2:3b. Also supported: /api/generate or /v1/chat/completions endpoints.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section(header: Text("API Key")) {
                if let masked = savedKeyMasked {
                    HStack {
                        Text("Saved key:")
                        Spacer()
                        Text(masked)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("No key saved yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                TextField(providerKind == .openAI ? "Enter OpenAI API Key" : "Optional bearer token", text: $apiKey)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }

            Section {
                Button("Save") {
                    saveKey()
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let message = saveSuccessMessage {
                    Text(message)
                        .foregroundStyle(.green)
                        .font(.footnote)
                }
            }

            Section(header: Text("LLM Output Control")) {
                // Format picker
                Picker("Output format", selection: $outputFormat) {
                    Text("Plain text").tag(AppSettings.OutputFormat.plainText)
                    Text("JSON (schema)").tag(AppSettings.OutputFormat.jsonSchema)
                }
                .pickerStyle(.segmented)
                Text(helpTextForFormat)
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                // Max output tokens
                Toggle("Unlimited tokens", isOn: $isUnlimitedTokens)
                HStack {
                    Text("Max output tokens")
                    Spacer()
                    TextField("e.g. 256", text: $maxTokensText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 100)
                        .disabled(isUnlimitedTokens)
                }
                Text("Hard cap on output length.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                // Stop marker
                Toggle("Enable stop marker", isOn: $isStopMarkerEnabled)
                HStack {
                    Text("Stop marker")
                    Spacer()
                    TextField("<END>", text: $stopMarkerText)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 150)
                        .disabled(!isStopMarkerEnabled)
                }
                Text("Model ends with marker; app trims everything after it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(header: Text("Model")) {
                if providerKind == .openAI {
                    Picker("OpenAI model", selection: $selectedModelRaw) {
                        ForEach(OpenAIModel.allCases) { model in
                            Text(model.displayName).tag(model.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                } else {
                    TextField("Model name", text: $selectedModelRaw)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Text(modelDescriptionText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(header: Text("Instructions preset")) {
                Picker("Preset", selection: $instructionPreset) {
                    ForEach(AppSettings.InstructionPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.menu)

                Text("High-level instructions that are sent with your prompt.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(header: Text("Token counting")) {
                Picker("Counter", selection: $tokenCounterMode) {
                    Text("Remote preflight").tag(AppSettings.TokenCounterModeSetting.remotePreflight)
                    Text("Local estimate").tag(AppSettings.TokenCounterModeSetting.localEstimate)
                }
                .pickerStyle(.segmented)

                Picker("Overflow handling", selection: $overflowSendMode) {
                    Text("Block before send").tag(AppSettings.OverflowSendModeSetting.blockBeforeSend)
                    Text("Allow send").tag(AppSettings.OverflowSendModeSetting.allowSendToShowBreak)
                }
                .pickerStyle(.menu)
            }

            Section(header: Text("Logging")) {
                Toggle("Verbose agent logs", isOn: $verboseLogging)
                Text("When enabled, each LLM turn is printed as a structured multi-line log block.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(header: Text("Invariants")) {
                Picker("Invariant enforcement mode", selection: $invariantEnforcementMode) {
                    ForEach(AppSettings.InvariantEnforcementMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.menu)

                Text("Prompt + Validation: adds anti-echo refusal guidance. Validation Only: keeps invariants in prompt but disables extra refusal-policy instructions.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(header: Text("Context Compression")) {
                Toggle("Enable Compression", isOn: $contextCompressionEnabled)

                Stepper(value: $keepLastN, in: 1...100) {
                    Text("Keep last N messages: \(keepLastN)")
                }
                .disabled(!contextCompressionEnabled)

                Stepper(value: $summarizeChunkSize, in: 1...50) {
                    Text("Summarize chunk size K: \(summarizeChunkSize)")
                }
                .disabled(!contextCompressionEnabled)

                Picker("Summary model", selection: $summaryModelRaw) {
                    ForEach(OpenAIModel.allCases) { model in
                        Text(model.displayName).tag(model.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .disabled(!contextCompressionEnabled)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Summary max tokens")
                        Spacer()
                        Text("\(Int(summaryMaxTokens))")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $summaryMaxTokens, in: 400...800, step: 10)
                        .disabled(!contextCompressionEnabled)
                }
            }

            Section(header: Text("Context Strategy")) {
                Picker("Strategy", selection: $contextStrategyKind) {
                    ForEach(ContextStrategyKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.menu)

                Stepper(value: $contextWindowSize, in: 6...30) {
                    Text("Window N: \(contextWindowSize)")
                }

                Text("Used by Sliding/Facts/Branching when selecting recent messages for request context.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section(header: Text("Generation")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Temperature")
                        Spacer()
                        Text(String(format: "%.1f", temperature))
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $temperature, in: 0.0...2.0, step: 0.1)
                }
                Text("Controls randomness. Lower values (0.0-0.5) are more deterministic, higher values (1.0-2.0) are more creative.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("Top P")
                    Spacer()
                    TextField("auto", text: $topPText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 100)
                }
                Text("Applies nucleus sampling when supported. OpenAI and Ollama can use this.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                if providerKind == .localHTTP {
                    HStack {
                        Text("Top K")
                        Spacer()
                        TextField("auto", text: $topKText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                    }

                    HStack {
                        Text("Repeat penalty")
                        Spacer()
                        TextField("auto", text: $repeatPenaltyText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                    }

                    HStack {
                        Text("Context window")
                        Spacer()
                        TextField("auto", text: $generationContextWindowText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 100)
                    }

                    Text("These local-only fields map to Ollama options: top_k, repeat_penalty and num_ctx.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Local-only controls such as top_k, repeat_penalty and num_ctx are hidden for OpenAI and are not sent.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section(header: Text("MCP")) {
                NavigationLink("MCP Weather Tool") {
                    WeatherToolView()
                }

                NavigationLink("MCP Pipeline Demo") {
                    PipelineDemoView()
                }

                NavigationLink("MCP Servers") {
                    MCPServersView(viewModel: mcpViewModel)
                }

                NavigationLink("Unified Tool Registry") {
                    MCPToolRegistryView(viewModel: mcpViewModel)
                }

                HStack {
                    Text("Connected")
                    Spacer()
                    Text("\(mcpViewModel.snapshot.connectedServerCount)/\(mcpViewModel.snapshot.enabledServerCount)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Discovered tools")
                    Spacer()
                    Text("\(mcpViewModel.snapshot.registry.tools.count)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Button(mcpViewModel.isRefreshing ? "Refreshing..." : "Refresh All MCP Servers") {
                    Task {
                        await mcpViewModel.refreshAll()
                    }
                }
                .disabled(mcpViewModel.isRefreshing)
            }

            Section(header: Text("RAG")) {
                TextField("Base URL", text: $ragBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Stepper("Default top K: \(ragDefaultTopK)", value: $ragDefaultTopK, in: 1...50)

                Picker("Default strategy", selection: $ragDefaultStrategy) {
                    ForEach(RAGDefaultStrategyOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)

                Stepper("Fixed chunk size: \(ragFixedBuildChunkSize)", value: $ragFixedBuildChunkSize, in: 64...20_000, step: 32)
                Stepper("Fixed overlap: \(ragFixedBuildOverlap)", value: $ragFixedBuildOverlap, in: 0...5_000, step: 8)
                Stepper("Structured chunk size: \(ragStructuredBuildChunkSize)", value: $ragStructuredBuildChunkSize, in: 64...20_000, step: 32)
                Stepper("Structured overlap: \(ragStructuredBuildOverlap)", value: $ragStructuredBuildOverlap, in: 0...5_000, step: 8)

                Text("These defaults are used by RAG Debug Tools when building fixed or structured indexes.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Text("Generation backend for a specific RAG chat is selected in Chat Memory. Local generation uses the Custom HTTP provider settings above.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                NavigationLink("RAG Debug Tools") {
                    RAGDebugView()
                }
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            loadExistingKey()
            loadSettings()
            mcpViewModel.load()
        }
        .onChange(of: providerKind) { newValue in
            AppSettings.setLLMProviderKind(newValue)
            selectedModelRaw = AppSettings.model(for: newValue)
            if newValue == .openAI, OpenAIModel(rawValue: selectedModelRaw) == nil {
                selectedModelRaw = OpenAIModel.gpt52.rawValue
                AppSettings.setLLMModel(selectedModelRaw, for: .openAI)
            }
        }
        .onChange(of: customBaseURL) { newValue in
            AppSettings.setCustomLLMBaseURLString(newValue)
        }
        .onChange(of: selectedModelRaw) { newValue in
            AppSettings.setLLMModel(newValue, for: providerKind)
        }
        .onChange(of: outputFormat) { newValue in
            AppSettings.setOutputFormat(newValue)
        }
        .onChange(of: isUnlimitedTokens) { _ in
            persistMaxTokens()
        }
        .onChange(of: maxTokensText) { _ in
            persistMaxTokens()
        }
        .onChange(of: isStopMarkerEnabled) { _ in
            persistStopMarker()
        }
        .onChange(of: stopMarkerText) { _ in
            persistStopMarker()
        }
        .onChange(of: instructionPreset) { newValue in
            AppSettings.setInstructionPreset(newValue)
        }
        .onChange(of: temperature) { newValue in
            AppSettings.setTemperature(newValue)
        }
        .onChange(of: topPText) { _ in
            persistTopP()
        }
        .onChange(of: topKText) { _ in
            persistTopK()
        }
        .onChange(of: repeatPenaltyText) { _ in
            persistRepeatPenalty()
        }
        .onChange(of: generationContextWindowText) { _ in
            persistGenerationContextWindow()
        }
        .onChange(of: tokenCounterMode) { newValue in
            AppSettings.setTokenCounterMode(newValue)
        }
        .onChange(of: overflowSendMode) { newValue in
            AppSettings.setOverflowSendMode(newValue)
        }
        .onChange(of: verboseLogging) { newValue in
            AppSettings.setVerboseLogging(newValue)
        }
        .onChange(of: invariantEnforcementMode) { newValue in
            AppSettings.setInvariantEnforcementMode(newValue)
        }
        .onChange(of: contextCompressionEnabled) { newValue in
            AppSettings.setContextCompressionEnabled(newValue)
        }
        .onChange(of: keepLastN) { newValue in
            AppSettings.setKeepLastN(newValue)
        }
        .onChange(of: summarizeChunkSize) { newValue in
            AppSettings.setSummarizeChunkSize(newValue)
        }
        .onChange(of: summaryModelRaw) { newValue in
            AppSettings.setSummaryModel(newValue)
        }
        .onChange(of: summaryMaxTokens) { newValue in
            AppSettings.setSummaryMaxTokens(Int(newValue))
        }
        .onChange(of: contextStrategyKind) { newValue in
            AppSettings.setContextStrategyKind(newValue)
        }
        .onChange(of: contextWindowSize) { newValue in
            AppSettings.setContextWindowSize(newValue)
        }
        .onChange(of: ragBaseURL) { newValue in
            AppSettings.setRAGBaseURL(newValue)
        }
        .onChange(of: ragDefaultTopK) { newValue in
            AppSettings.setRAGDefaultTopK(newValue)
        }
        .onChange(of: ragDefaultStrategy) { newValue in
            AppSettings.setRAGDefaultStrategy(newValue.strategy)
        }
        .onChange(of: ragFixedBuildChunkSize) { newValue in
            AppSettings.setRAGFixedBuildChunkSize(newValue)
        }
        .onChange(of: ragFixedBuildOverlap) { newValue in
            AppSettings.setRAGFixedBuildOverlap(newValue)
        }
        .onChange(of: ragStructuredBuildChunkSize) { newValue in
            AppSettings.setRAGStructuredBuildChunkSize(newValue)
        }
        .onChange(of: ragStructuredBuildOverlap) { newValue in
            AppSettings.setRAGStructuredBuildOverlap(newValue)
        }
    }

    private var selectedModel: OpenAIModel {
        OpenAIModel(rawValue: selectedModelRaw) ?? .gpt52
    }

    private var modelDescriptionText: String {
        if providerKind == .openAI {
            return "Selected: \(selectedModel.displayName) (\(selectedModel.rawValue))"
        }
        let trimmed = selectedModelRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Enter the model identifier exposed by your HTTP backend." : "Selected model: \(trimmed)"
    }

    private var helpTextForFormat: String {
        switch outputFormat {
        case .plainText:
            return "Free-form text output."
        case .jsonSchema:
            return "Forces valid JSON output using a schema."
        }
    }

    private func loadExistingKey() {
        if let existing = keychain.readKey(), !existing.isEmpty {
            // Do not prefill the text field with the real key; show only a masked version.
            let maskCount = min(existing.count, 10)
            savedKeyMasked = String(repeating: "•", count: maskCount)
        } else {
            savedKeyMasked = nil
        }
    }

    private func saveKey() {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if keychain.save(key: trimmed) {
            apiKey = ""
            saveSuccessMessage = "API key saved successfully."
            loadExistingKey()
        } else {
            saveSuccessMessage = "Failed to save API key. Please try again."
        }
    }

    // MARK: - LLM settings

    private func loadSettings() {
        providerKind = AppSettings.llmProviderKind()
        selectedModelRaw = AppSettings.model(for: providerKind)
        customBaseURL = AppSettings.customLLMBaseURLString()

        // Format
        outputFormat = AppSettings.outputFormat()

        // Max tokens
        if let tokens = AppSettings.maxOutputTokens() {
            isUnlimitedTokens = false
            maxTokensText = String(tokens)
        } else {
            isUnlimitedTokens = true
            maxTokensText = ""
        }

        // Stop marker
        if let marker = AppSettings.stopMarker(), !marker.isEmpty {
            isStopMarkerEnabled = true
            stopMarkerText = marker
        } else {
            isStopMarkerEnabled = false
            stopMarkerText = ""
        }

        instructionPreset = AppSettings.instructionPreset()
        tokenCounterMode = AppSettings.tokenCounterMode()
        overflowSendMode = AppSettings.overflowSendMode()
        verboseLogging = AppSettings.verboseLogging()
        invariantEnforcementMode = AppSettings.invariantEnforcementMode()
        contextCompressionEnabled = AppSettings.contextCompressionEnabled()
        keepLastN = AppSettings.keepLastN()
        summarizeChunkSize = AppSettings.summarizeChunkSize()
        summaryModelRaw = AppSettings.summaryModel()
        summaryMaxTokens = Double(AppSettings.summaryMaxTokens())
        contextStrategyKind = AppSettings.contextStrategyKind()
        contextWindowSize = AppSettings.contextWindowSize()
        ragBaseURL = AppSettings.ragBaseURL()
        ragDefaultTopK = AppSettings.ragDefaultTopK()
        ragFixedBuildChunkSize = AppSettings.ragFixedBuildChunkSize()
        ragFixedBuildOverlap = AppSettings.ragFixedBuildOverlap()
        ragStructuredBuildChunkSize = AppSettings.ragStructuredBuildChunkSize()
        ragStructuredBuildOverlap = AppSettings.ragStructuredBuildOverlap()
        ragDefaultStrategy = {
            switch AppSettings.ragDefaultStrategy() {
            case .fixed:
                return .fixed
            case .structured:
                return .structured
            case nil:
                return .auto
            }
        }()

        // Temperature
        temperature = AppSettings.temperature()
        topPText = AppSettings.topP().map { String($0) } ?? ""
        topKText = AppSettings.topK().map(String.init) ?? ""
        repeatPenaltyText = AppSettings.repeatPenalty().map { String($0) } ?? ""
        generationContextWindowText = AppSettings.generationContextWindow().map(String.init) ?? ""
    }

    private func persistMaxTokens() {
        guard !isUnlimitedTokens else {
            AppSettings.setMaxOutputTokens(nil)
            return
        }

        // Only digits allowed; invalid input treated as nil (unlimited)
        let digitsOnly = maxTokensText.filter { $0.isNumber }
        if digitsOnly != maxTokensText {
            maxTokensText = digitsOnly
        }

        if let value = Int(digitsOnly), (16...1024).contains(value) {
            AppSettings.setMaxOutputTokens(value)
        } else {
            AppSettings.setMaxOutputTokens(nil)
        }
    }

    private func persistStopMarker() {
        guard isStopMarkerEnabled else {
            AppSettings.setStopMarker(nil)
            return
        }

        AppSettings.setStopMarker(stopMarkerText.isEmpty ? nil : stopMarkerText)
    }

    private func persistTopP() {
        let filtered = topPText.filter { $0.isNumber || $0 == "." }
        if filtered != topPText {
            topPText = filtered
        }
        AppSettings.setTopP(Double(filtered))
    }

    private func persistTopK() {
        let filtered = topKText.filter(\.isNumber)
        if filtered != topKText {
            topKText = filtered
        }
        AppSettings.setTopK(Int(filtered))
    }

    private func persistRepeatPenalty() {
        let filtered = repeatPenaltyText.filter { $0.isNumber || $0 == "." }
        if filtered != repeatPenaltyText {
            repeatPenaltyText = filtered
        }
        AppSettings.setRepeatPenalty(Double(filtered))
    }

    private func persistGenerationContextWindow() {
        let filtered = generationContextWindowText.filter(\.isNumber)
        if filtered != generationContextWindowText {
            generationContextWindowText = filtered
        }
        AppSettings.setGenerationContextWindow(Int(filtered))
    }
}
