import Foundation

enum AISettingsKeys {
    static let provider = "ai.provider"
    static let model = "ai.model"
    static let openAIModel = "ai.openai_model"
    static let customModel = "ai.custom_model"
    static let customBaseURL = "ai.custom_base_url"
    static let providerTimeout = "ai.provider_timeout"
}

enum OpenAIModel: String, CaseIterable, Identifiable {
    case gpt52 = "gpt-5.2"
    case gpt51 = "gpt-5.1"
    case gpt5Mini = "gpt-5-mini"
    case gpt5Nano = "gpt-5-nano"
    case gpt41 = "gpt-4.1"
    case gpt41Mini = "gpt-4.1-mini"
    case gpt41Nano = "gpt-4.1-nano"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gpt52:
            return "GPT-5.2"
        case .gpt51:
            return "GPT-5.1"
        case .gpt5Mini:
            return "GPT-5 mini"
        case .gpt5Nano:
            return "GPT-5 nano"
        case .gpt41:
            return "GPT-4.1"
        case .gpt41Mini:
            return "GPT-4.1 mini"
        case .gpt41Nano:
            return "GPT-4.1 nano"
        }
    }
}

/// Lightweight wrapper around `UserDefaults` for app-wide settings.
struct AppSettings {

    enum OutputFormat: String {
        case plainText
        case jsonSchema
    }

    enum InstructionPreset: String, CaseIterable, Identifiable {
        case none
        case stepByStep
        case promptThenUse
        case experts

        var id: String { rawValue }

        var title: String {
            switch self {
            case .none:
                return "No instructions"
            case .stepByStep:
                return "Solve step-by-step"
            case .promptThenUse:
                return "First write a prompt, then use it"
            case .experts:
                return "Group of experts"
            }
        }

        /// Concrete instruction string for the preset, or `nil` for none.
        var instructionsString: String? {
            switch self {
            case .none:
                return nil
            case .stepByStep:
                return "Solve step-by-step. Keep reasoning concise and provide the final answer."
            case .promptThenUse:
                return "First, create a short, high-quality prompt that would solve the user’s task. Then, using that prompt, produce the final answer. Output ONLY the final answer (not the intermediate prompt)."
            case .experts:
                return "You are a group of experts: Analyst, Engineer, Critic. Each expert provides their solution separately with a short heading. Then provide a final consolidated answer."
            }
        }
    }

    enum TokenCounterModeSetting: String {
        case remotePreflight
        case localEstimate
    }

    enum OverflowSendModeSetting: String {
        case blockBeforeSend
        case allowSendToShowBreak
    }

    enum InvariantEnforcementMode: String, CaseIterable, Identifiable {
        case promptAndValidation
        case validationOnly

        var id: String { rawValue }

        var title: String {
            switch self {
            case .promptAndValidation:
                return "Prompt + Validation"
            case .validationOnly:
                return "Validation Only"
            }
        }
    }

    private static let defaults = UserDefaults.standard

    private enum Keys {
        static let llmProvider = AISettingsKeys.provider
        static let llmLegacyModel = AISettingsKeys.model
        static let llmOpenAIModel = AISettingsKeys.openAIModel
        static let llmCustomModel = AISettingsKeys.customModel
        static let llmCustomBaseURL = AISettingsKeys.customBaseURL
        static let llmProviderTimeout = AISettingsKeys.providerTimeout
        static let outputFormat = "app_output_format"
        static let maxOutputTokens = "app_max_output_tokens"
        static let stopMarker = "app_stop_marker"
        static let instructionPreset = "llm_instruction_preset"
        static let temperature = "app_temperature"
        static let topP = "app_top_p"
        static let topK = "app_top_k"
        static let repeatPenalty = "app_repeat_penalty"
        static let generationContextWindow = "app_generation_context_window"
        static let tokenCounterMode = "app_token_counter_mode"
        static let overflowSendMode = "app_overflow_send_mode"
        static let verboseLogging = "app_verbose_logging"
        static let contextCompressionEnabled = "app_context_compression_enabled"
        static let keepLastN = "app_keep_last_n"
        static let summarizeChunkSize = "app_summarize_chunk_size"
        static let summaryModel = "app_summary_model"
        static let summaryMaxTokens = "app_summary_max_tokens"
        static let contextStrategyKind = "app_context_strategy_kind"
        static let contextWindowSize = "app_context_window_size"
        static let invariantEnforcementMode = "app_invariant_enforcement_mode"
        static let mcpServerURL = "app_mcp_server_url"
        static let mcpServerConfigs = "app_mcp_server_configs"
        static let ragBaseURL = "app_rag_base_url"
        static let ragDefaultTopK = "app_rag_default_top_k"
        static let ragDefaultStrategy = "app_rag_default_strategy"
        static let ragTopKBeforeFilter = "app_rag_top_k_before_filter"
        static let ragTopKAfterFilter = "app_rag_top_k_after_filter"
        static let ragSimilarityThreshold = "app_rag_similarity_threshold"
        static let ragFixedBuildChunkSize = "app_rag_fixed_build_chunk_size"
        static let ragFixedBuildOverlap = "app_rag_fixed_build_overlap"
        static let ragStructuredBuildChunkSize = "app_rag_structured_build_chunk_size"
        static let ragStructuredBuildOverlap = "app_rag_structured_build_overlap"
    }

    // MARK: - Output format

    static func llmProviderKind() -> LLMProviderKind {
        if let raw = defaults.string(forKey: Keys.llmProvider),
           let value = LLMProviderKind(rawValue: raw) {
            return value
        }
        return .openAI
    }

    static func setLLMProviderKind(_ provider: LLMProviderKind) {
        defaults.set(provider.rawValue, forKey: Keys.llmProvider)
    }

    static func activeLLMModel() -> String {
        model(for: llmProviderKind())
    }

    static func setActiveLLMModel(_ model: String) {
        setLLMModel(model, for: llmProviderKind())
    }

    static func model(for provider: LLMProviderKind) -> String {
        switch provider {
        case .openAI:
            let stored = defaults.string(forKey: Keys.llmOpenAIModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !stored.isEmpty {
                return stored
            }

            let legacy = defaults.string(forKey: Keys.llmLegacyModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if OpenAIModel(rawValue: legacy) != nil {
                return legacy
            }

            return OpenAIModel.gpt52.rawValue

        case .localHTTP:
            let stored = defaults.string(forKey: Keys.llmCustomModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !stored.isEmpty {
                return stored
            }

            let legacy = defaults.string(forKey: Keys.llmLegacyModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !legacy.isEmpty {
                return legacy
            }

            return "llama3.2:3b"
        }
    }

    static func setLLMModel(_ model: String, for provider: LLMProviderKind) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)

        switch provider {
        case .openAI:
            if trimmed.isEmpty {
                defaults.removeObject(forKey: Keys.llmOpenAIModel)
            } else {
                defaults.set(trimmed, forKey: Keys.llmOpenAIModel)
            }
        case .localHTTP:
            if trimmed.isEmpty {
                defaults.removeObject(forKey: Keys.llmCustomModel)
            } else {
                defaults.set(trimmed, forKey: Keys.llmCustomModel)
            }
        }
    }

    static func customLLMBaseURLString() -> String {
        let stored = defaults.string(forKey: Keys.llmCustomBaseURL)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty ? "http://127.0.0.1:11434" : stored
    }

    static func setCustomLLMBaseURLString(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Keys.llmCustomBaseURL)
        } else {
            defaults.set(trimmed, forKey: Keys.llmCustomBaseURL)
        }
    }

    static func llmProviderTimeout() -> TimeInterval {
        if defaults.object(forKey: Keys.llmProviderTimeout) == nil {
            return 60
        }
        let value = defaults.double(forKey: Keys.llmProviderTimeout)
        return max(10, value)
    }

    static func setLLMProviderTimeout(_ timeout: TimeInterval) {
        defaults.set(max(10, timeout), forKey: Keys.llmProviderTimeout)
    }

    static func configuration(for provider: LLMProviderKind, apiKey: String?) -> LLMEndpointConfiguration {
        let model = model(for: provider)
        let timeout = llmProviderTimeout()

        switch provider {
        case .openAI:
            return LLMEndpointConfiguration(
                providerKind: .openAI,
                model: model,
                baseURL: nil,
                apiKey: apiKey,
                timeout: timeout
            )
        case .localHTTP:
            let baseURL = URL(string: customLLMBaseURLString().trimmingCharacters(in: .whitespacesAndNewlines))
            return LLMEndpointConfiguration(
                providerKind: .localHTTP,
                model: model,
                baseURL: baseURL,
                apiKey: apiKey,
                timeout: timeout
            )
        }
    }

    static func activeLLMConfiguration(apiKey: String?) -> LLMEndpointConfiguration {
        configuration(for: llmProviderKind(), apiKey: apiKey)
    }

    static func outputFormat() -> OutputFormat {
        if let raw = defaults.string(forKey: Keys.outputFormat),
           let value = OutputFormat(rawValue: raw) {
            return value
        }
        return .plainText
    }

    static func setOutputFormat(_ format: OutputFormat) {
        defaults.set(format.rawValue, forKey: Keys.outputFormat)
    }

    // MARK: - Max output tokens

    /// Returns the saved max output tokens, or `nil` for unlimited.
    static func maxOutputTokens() -> Int? {
        let value = defaults.integer(forKey: Keys.maxOutputTokens)
        if defaults.object(forKey: Keys.maxOutputTokens) == nil {
            // No value stored -> unlimited
            return nil
        }
        return value > 0 ? value : nil
    }

    /// Persists the max output tokens. Pass `nil` for unlimited.
    static func setMaxOutputTokens(_ tokens: Int?) {
        if let tokens, tokens > 0 {
            defaults.set(tokens, forKey: Keys.maxOutputTokens)
        } else {
            defaults.removeObject(forKey: Keys.maxOutputTokens)
        }
    }

    // MARK: - Stop marker

    /// Returns the saved stop marker text, or `nil` if disabled.
    static func stopMarker() -> String? {
        guard let value = defaults.string(forKey: Keys.stopMarker)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else {
            return nil
        }
        return value
    }

    /// Persists the stop marker. Pass `nil` or empty to disable.
    static func setStopMarker(_ marker: String?) {
        let trimmed = marker?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Keys.stopMarker)
        } else {
            defaults.set(trimmed, forKey: Keys.stopMarker)
        }
    }

    // MARK: - Instruction preset

    static func instructionPreset() -> InstructionPreset {
        if let raw = defaults.string(forKey: Keys.instructionPreset),
           let value = InstructionPreset(rawValue: raw) {
            return value
        }
        return .none
    }

    static func setInstructionPreset(_ preset: InstructionPreset) {
        defaults.set(preset.rawValue, forKey: Keys.instructionPreset)
    }

    // MARK: - Temperature

    /// Returns the saved temperature value, or 0.7 (default) if not set.
    static func temperature() -> Double {
        if defaults.object(forKey: Keys.temperature) == nil {
            return 0.7
        }
        let value = defaults.double(forKey: Keys.temperature)
        return value.clamped(to: 0.0...2.0)
    }

    /// Persists the temperature value (0.0 to 2.0).
    static func setTemperature(_ temperature: Double) {
        let clamped = temperature.clamped(to: 0.0...2.0)
        defaults.set(clamped, forKey: Keys.temperature)
    }

    // MARK: - Advanced generation parameters

    static func topP() -> Double? {
        guard defaults.object(forKey: Keys.topP) != nil else { return nil }
        let value = defaults.double(forKey: Keys.topP)
        guard value > 0 else { return nil }
        return value.clamped(to: 0.0...1.0)
    }

    static func setTopP(_ value: Double?) {
        guard let value, value > 0 else {
            defaults.removeObject(forKey: Keys.topP)
            return
        }
        defaults.set(value.clamped(to: 0.0...1.0), forKey: Keys.topP)
    }

    static func topK() -> Int? {
        guard defaults.object(forKey: Keys.topK) != nil else { return nil }
        let value = defaults.integer(forKey: Keys.topK)
        return value > 0 ? value : nil
    }

    static func setTopK(_ value: Int?) {
        guard let value, value > 0 else {
            defaults.removeObject(forKey: Keys.topK)
            return
        }
        defaults.set(value, forKey: Keys.topK)
    }

    static func repeatPenalty() -> Double? {
        guard defaults.object(forKey: Keys.repeatPenalty) != nil else { return nil }
        let value = defaults.double(forKey: Keys.repeatPenalty)
        return value > 0 ? value : nil
    }

    static func setRepeatPenalty(_ value: Double?) {
        guard let value, value > 0 else {
            defaults.removeObject(forKey: Keys.repeatPenalty)
            return
        }
        defaults.set(value, forKey: Keys.repeatPenalty)
    }

    static func generationContextWindow() -> Int? {
        guard defaults.object(forKey: Keys.generationContextWindow) != nil else { return nil }
        let value = defaults.integer(forKey: Keys.generationContextWindow)
        return value > 0 ? value : nil
    }

    static func setGenerationContextWindow(_ value: Int?) {
        guard let value, value > 0 else {
            defaults.removeObject(forKey: Keys.generationContextWindow)
            return
        }
        defaults.set(value, forKey: Keys.generationContextWindow)
    }

    static func generationConfig() -> LLMGenerationConfig {
        LLMGenerationConfig(
            temperature: temperature(),
            maxTokens: maxOutputTokens(),
            topK: topK(),
            topP: topP(),
            repeatPenalty: repeatPenalty(),
            contextWindow: generationContextWindow()
        )
    }

    // MARK: - Token counter mode

    static func tokenCounterMode() -> TokenCounterModeSetting {
        if let raw = defaults.string(forKey: Keys.tokenCounterMode),
           let value = TokenCounterModeSetting(rawValue: raw) {
            return value
        }
        return .remotePreflight
    }

    static func setTokenCounterMode(_ mode: TokenCounterModeSetting) {
        defaults.set(mode.rawValue, forKey: Keys.tokenCounterMode)
    }

    // MARK: - Overflow send mode

    static func overflowSendMode() -> OverflowSendModeSetting {
        if let raw = defaults.string(forKey: Keys.overflowSendMode),
           let value = OverflowSendModeSetting(rawValue: raw) {
            return value
        }
        return .blockBeforeSend
    }

    static func setOverflowSendMode(_ mode: OverflowSendModeSetting) {
        defaults.set(mode.rawValue, forKey: Keys.overflowSendMode)
    }

    // MARK: - Logging

    static func verboseLogging() -> Bool {
        if defaults.object(forKey: Keys.verboseLogging) == nil {
            return false
        }
        return defaults.bool(forKey: Keys.verboseLogging)
    }

    static func setVerboseLogging(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.verboseLogging)
    }

    // MARK: - Context compression

    static func contextCompressionEnabled() -> Bool {
        if defaults.object(forKey: Keys.contextCompressionEnabled) == nil {
            return true
        }
        return defaults.bool(forKey: Keys.contextCompressionEnabled)
    }

    static func setContextCompressionEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Keys.contextCompressionEnabled)
    }

    static func keepLastN() -> Int {
        let value = defaults.integer(forKey: Keys.keepLastN)
        if defaults.object(forKey: Keys.keepLastN) == nil {
            return 14
        }
        return max(1, value)
    }

    static func setKeepLastN(_ value: Int) {
        defaults.set(max(1, value), forKey: Keys.keepLastN)
    }

    static func summarizeChunkSize() -> Int {
        let value = defaults.integer(forKey: Keys.summarizeChunkSize)
        if defaults.object(forKey: Keys.summarizeChunkSize) == nil {
            return 10
        }
        return max(1, value)
    }

    static func setSummarizeChunkSize(_ value: Int) {
        defaults.set(max(1, value), forKey: Keys.summarizeChunkSize)
    }

    static func summaryModel() -> String {
        if let raw = defaults.string(forKey: Keys.summaryModel), !raw.isEmpty {
            return raw
        }
        return OpenAIModel.gpt41Mini.rawValue
    }

    static func setSummaryModel(_ model: String) {
        defaults.set(model, forKey: Keys.summaryModel)
    }

    static func summaryMaxTokens() -> Int {
        let value = defaults.integer(forKey: Keys.summaryMaxTokens)
        if defaults.object(forKey: Keys.summaryMaxTokens) == nil {
            return 500
        }
        return max(64, value)
    }

    static func setSummaryMaxTokens(_ value: Int) {
        defaults.set(max(64, value), forKey: Keys.summaryMaxTokens)
    }

    // MARK: - Context strategy

    static func contextStrategyKind() -> ContextStrategyKind {
        if let raw = defaults.string(forKey: Keys.contextStrategyKind),
           let value = ContextStrategyKind(rawValue: raw) {
            return value
        }
        return .slidingWindow
    }

    static func setContextStrategyKind(_ kind: ContextStrategyKind) {
        defaults.set(kind.rawValue, forKey: Keys.contextStrategyKind)
    }

    static func contextWindowSize() -> Int {
        let value = defaults.integer(forKey: Keys.contextWindowSize)
        if defaults.object(forKey: Keys.contextWindowSize) == nil {
            return 14
        }
        return max(6, min(30, value))
    }

    static func setContextWindowSize(_ value: Int) {
        defaults.set(max(6, min(30, value)), forKey: Keys.contextWindowSize)
    }

    // MARK: - Invariant enforcement mode

    static func invariantEnforcementMode() -> InvariantEnforcementMode {
        if let raw = defaults.string(forKey: Keys.invariantEnforcementMode),
           let value = InvariantEnforcementMode(rawValue: raw) {
            return value
        }
        return .promptAndValidation
    }

    static func setInvariantEnforcementMode(_ mode: InvariantEnforcementMode) {
        defaults.set(mode.rawValue, forKey: Keys.invariantEnforcementMode)
    }

    // MARK: - MCP

    static func mcpServerURL() -> String {
        if let first = mcpServerConfigs().first?.endpoint.trimmingCharacters(in: .whitespacesAndNewlines),
           !first.isEmpty {
            return first
        }

        if let raw = defaults.string(forKey: Keys.mcpServerURL)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return raw
        }
        return "http://127.0.0.1:8000/mcp"
    }

    static func setMCPServerURL(_ url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Keys.mcpServerURL)
            return
        }
        defaults.set(trimmed, forKey: Keys.mcpServerURL)

        var configs = mcpServerConfigs()
        if configs.isEmpty {
            configs = [.legacyDefault(endpoint: trimmed)]
        } else {
            configs[0].endpoint = trimmed
        }
        setMCPServerConfigs(configs)
    }

    static func mcpServerConfigs() -> [MCPServerConfig] {
        if let data = defaults.data(forKey: Keys.mcpServerConfigs),
           let decoded = try? JSONDecoder().decode([MCPServerConfig].self, from: data),
           !decoded.isEmpty {
            return decoded
        }

        return [.legacyDefault(endpoint: legacyMCPServerURL())]
    }

    static func setMCPServerConfigs(_ configs: [MCPServerConfig]) {
        let normalized = configs.filter {
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !$0.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }

        if normalized.isEmpty {
            defaults.removeObject(forKey: Keys.mcpServerConfigs)
            return
        }

        if let data = try? JSONEncoder().encode(normalized) {
            defaults.set(data, forKey: Keys.mcpServerConfigs)
            defaults.set(normalized[0].endpoint.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.mcpServerURL)
        }
    }

    private static func legacyMCPServerURL() -> String {
        if let raw = defaults.string(forKey: Keys.mcpServerURL)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return raw
        }

        return "http://127.0.0.1:8000/mcp"
    }

    // MARK: - RAG

    static func ragBaseURL() -> String {
        if let raw = defaults.string(forKey: Keys.ragBaseURL)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return raw
        }
        return "http://127.0.0.1:8001"
    }

    static func setRAGBaseURL(_ url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: Keys.ragBaseURL)
        } else {
            defaults.set(trimmed, forKey: Keys.ragBaseURL)
        }
    }

    static func ragDefaultTopK() -> Int {
        let value = defaults.integer(forKey: Keys.ragDefaultTopK)
        if defaults.object(forKey: Keys.ragDefaultTopK) == nil {
            return 5
        }
        return max(1, min(50, value))
    }

    static func setRAGDefaultTopK(_ value: Int) {
        defaults.set(max(1, min(50, value)), forKey: Keys.ragDefaultTopK)
    }

    static func ragDefaultStrategy() -> RAGStrategy? {
        guard let raw = defaults.string(forKey: Keys.ragDefaultStrategy),
              !raw.isEmpty else {
            return nil
        }
        return RAGStrategy(rawValue: raw)
    }

    static func setRAGDefaultStrategy(_ strategy: RAGStrategy?) {
        if let strategy {
            defaults.set(strategy.rawValue, forKey: Keys.ragDefaultStrategy)
        } else {
            defaults.removeObject(forKey: Keys.ragDefaultStrategy)
        }
    }

    static func ragTopKBeforeFilter() -> Int {
        let value = defaults.integer(forKey: Keys.ragTopKBeforeFilter)
        if defaults.object(forKey: Keys.ragTopKBeforeFilter) == nil {
            return 10
        }
        return max(1, min(100, value))
    }

    static func setRAGTopKBeforeFilter(_ value: Int) {
        defaults.set(max(1, min(100, value)), forKey: Keys.ragTopKBeforeFilter)
    }

    static func ragTopKAfterFilter() -> Int {
        let value = defaults.integer(forKey: Keys.ragTopKAfterFilter)
        if defaults.object(forKey: Keys.ragTopKAfterFilter) == nil {
            return 5
        }
        return max(1, min(100, value))
    }

    static func setRAGTopKAfterFilter(_ value: Int) {
        defaults.set(max(1, min(100, value)), forKey: Keys.ragTopKAfterFilter)
    }

    static func ragSimilarityThreshold() -> Double {
        let value = defaults.double(forKey: Keys.ragSimilarityThreshold)
        if defaults.object(forKey: Keys.ragSimilarityThreshold) == nil {
            return 0.65
        }
        return value.clamped(to: 0...1)
    }

    static func setRAGSimilarityThreshold(_ value: Double) {
        defaults.set(value.clamped(to: 0...1), forKey: Keys.ragSimilarityThreshold)
    }

    static func ragFixedBuildChunkSize() -> Int {
        let value = defaults.integer(forKey: Keys.ragFixedBuildChunkSize)
        if defaults.object(forKey: Keys.ragFixedBuildChunkSize) == nil {
            return 800
        }
        return max(64, min(20_000, value))
    }

    static func setRAGFixedBuildChunkSize(_ value: Int) {
        defaults.set(max(64, min(20_000, value)), forKey: Keys.ragFixedBuildChunkSize)
    }

    static func ragFixedBuildOverlap() -> Int {
        let value = defaults.integer(forKey: Keys.ragFixedBuildOverlap)
        if defaults.object(forKey: Keys.ragFixedBuildOverlap) == nil {
            return 120
        }
        return max(0, min(5_000, value))
    }

    static func setRAGFixedBuildOverlap(_ value: Int) {
        defaults.set(max(0, min(5_000, value)), forKey: Keys.ragFixedBuildOverlap)
    }

    static func ragStructuredBuildChunkSize() -> Int {
        let value = defaults.integer(forKey: Keys.ragStructuredBuildChunkSize)
        if defaults.object(forKey: Keys.ragStructuredBuildChunkSize) == nil {
            return 1_600
        }
        return max(64, min(20_000, value))
    }

    static func setRAGStructuredBuildChunkSize(_ value: Int) {
        defaults.set(max(64, min(20_000, value)), forKey: Keys.ragStructuredBuildChunkSize)
    }

    static func ragStructuredBuildOverlap() -> Int {
        let value = defaults.integer(forKey: Keys.ragStructuredBuildOverlap)
        if defaults.object(forKey: Keys.ragStructuredBuildOverlap) == nil {
            return 120
        }
        return max(0, min(5_000, value))
    }

    static func setRAGStructuredBuildOverlap(_ value: Int) {
        defaults.set(max(0, min(5_000, value)), forKey: Keys.ragStructuredBuildOverlap)
    }
}

extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        return Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
