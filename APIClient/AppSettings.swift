import Foundation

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

    private static let defaults = UserDefaults.standard

    private enum Keys {
        static let outputFormat = "app_output_format"
        static let maxOutputTokens = "app_max_output_tokens"
        static let stopMarker = "app_stop_marker"
        static let instructionPreset = "llm_instruction_preset"
    }

    // MARK: - Output format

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
}

