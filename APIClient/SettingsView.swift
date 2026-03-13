import SwiftUI

struct SettingsView: View {
    @State private var apiKey: String = ""
    @State private var savedKeyMasked: String? = nil
    @State private var saveSuccessMessage: String? = nil
    @AppStorage(AISettingsKeys.model) private var selectedModelRaw: String = OpenAIModel.gpt52.rawValue

    // LLM output control
    @State private var outputFormat: AppSettings.OutputFormat = .plainText
    @State private var maxTokensText: String = ""
    @State private var isUnlimitedTokens: Bool = true
    @State private var isStopMarkerEnabled: Bool = false
    @State private var stopMarkerText: String = ""

    @State private var instructionPreset: AppSettings.InstructionPreset = .none
    @AppStorage("app_temperature") private var temperature: Double = 0.7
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
    @State private var mcpServerURL: String = AppSettings.mcpServerURL()
    @State private var mcpStatus: String = "Idle"
    @State private var mcpSessionID: String?
    @State private var mcpTools: [MCPToolDescriptor] = []
    @State private var isLoadingMCPTools: Bool = false

    private let keychain: KeychainManaging = KeychainManager()
    private let mcpService = MCPService()

    var body: some View {
        Form {
            Section(header: Text("OpenAI API Key")) {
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

                TextField("Enter API Key", text: $apiKey)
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
                Picker("OpenAI model", selection: $selectedModelRaw) {
                    ForEach(OpenAIModel.allCases) { model in
                        Text(model.displayName).tag(model.rawValue)
                    }
                }
                .pickerStyle(.menu)

                Text("Selected: \(selectedModel.displayName) (\(selectedModel.rawValue))")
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

            Section(header: Text("Temperature")) {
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
            }

            Section(header: Text("MCP")) {
                NavigationLink("MCP Weather Tool") {
                    WeatherToolView()
                }

                NavigationLink("MCP Pipeline Demo") {
                    PipelineDemoView()
                }

                TextField("MCP endpoint", text: $mcpServerURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button(isLoadingMCPTools ? "Loading..." : "Load MCP Tools") {
                    Task { await loadMCPTools() }
                }
                .disabled(isLoadingMCPTools || mcpServerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                HStack {
                    Text("Status")
                    Spacer()
                    Text(mcpStatus)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Session ID")
                    Spacer()
                    Text(mcpSessionID ?? "—")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }

                if mcpTools.isEmpty {
                    Text("No tools loaded yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(mcpTools.enumerated()), id: \.offset) { item in
                        let tool = item.element
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tool.name)
                                .font(.body)
                            if let description = tool.description, !description.isEmpty {
                                Text(description)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            if OpenAIModel(rawValue: selectedModelRaw) == nil {
                selectedModelRaw = OpenAIModel.gpt52.rawValue
            }
            loadExistingKey()
            loadSettings()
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
        .onChange(of: mcpServerURL) { newValue in
            AppSettings.setMCPServerURL(newValue)
        }
    }

    private var selectedModel: OpenAIModel {
        OpenAIModel(rawValue: selectedModelRaw) ?? .gpt52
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
        mcpServerURL = AppSettings.mcpServerURL()

        // Temperature
        temperature = AppSettings.temperature()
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

    @MainActor
    private func loadMCPTools() async {
        isLoadingMCPTools = true
        mcpStatus = "Connecting..."
        mcpSessionID = nil
        mcpTools = []
        defer { isLoadingMCPTools = false }

        do {
            let result = try await mcpService.connectAndLoadTools(endpoint: mcpServerURL)
            mcpSessionID = result.sessionID
            mcpTools = result.tools
            mcpStatus = "Connected (\(result.tools.count) tools)"
        } catch {
            mcpStatus = "Failed: \(error.localizedDescription)"
        }
    }
}
