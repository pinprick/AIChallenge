import Foundation

/// Lightweight wrapper around `UserDefaults` for app-wide settings.
struct AppSettings {

    enum OutputFormat: String {
        case plainText
        case jsonSchema
    }

    private static let defaults = UserDefaults.standard

    private enum Keys {
        static let outputFormat = "app_output_format"
        static let maxOutputTokens = "app_max_output_tokens"
        static let stopMarker = "app_stop_marker"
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
}

