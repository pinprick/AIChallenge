import Foundation

enum WeatherToolServiceError: LocalizedError {
    case weatherToolNotFound

    var errorDescription: String? {
        switch self {
        case .weatherToolNotFound:
            return "Weather tool was not found on the MCP server."
        }
    }
}

struct WeatherToolResponse {
    let formatted: WeatherToolFormattedResult
    let rawResponse: String
}

final class WeatherToolService {
    private let mcpService: MCPService
    private let encoder: JSONEncoder

    init(mcpService: MCPService = MCPService()) {
        self.mcpService = mcpService
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    }

    func fetchWeather(endpoint: String, latitude: Double, longitude: Double) async throws -> WeatherToolResponse {
        let tools = try await mcpService.connectAndLoadTools(endpoint: endpoint).tools
        let toolName = try resolveToolName(from: tools)
        let result = try await mcpService.callTool(
            endpoint: endpoint,
            name: toolName,
            arguments: [
                "latitude": .number(latitude),
                "longitude": .number(longitude)
            ]
        )

        let payload = extractPayload(from: result)
        return WeatherToolResponse(
            formatted: makeFormattedResult(from: payload),
            rawResponse: makeRawResponse(result: result)
        )
    }

    private func resolveToolName(from tools: [MCPToolDescriptor]) throws -> String {
        if let exact = tools.first(where: { $0.name.caseInsensitiveCompare("weather") == .orderedSame }) {
            return exact.name
        }
        if let partial = tools.first(where: { $0.name.localizedCaseInsensitiveContains("weather") }) {
            return partial.name
        }
        throw WeatherToolServiceError.weatherToolNotFound
    }

    private func makeFormattedResult(from payload: RawJSONValue?) -> WeatherToolFormattedResult {
        WeatherToolFormattedResult(
            temperature: valueString(for: "temperature", in: payload),
            windspeed: valueString(for: "windspeed", in: payload),
            winddirection: valueString(for: "winddirection", in: payload),
            weathercode: valueString(for: "weathercode", in: payload),
            time: valueString(for: "time", in: payload),
            latitude: valueString(for: "latitude", in: payload),
            longitude: valueString(for: "longitude", in: payload)
        )
    }

    private func makeRawResponse(result: MCPToolCallResult) -> String {
        if let data = try? encoder.encode(result), let text = String(data: data, encoding: .utf8) {
            return text
        }

        let fallbackText = result.content?
            .compactMap(\.text)
            .joined(separator: "\n\n")
        return fallbackText?.isEmpty == false ? fallbackText! : "No raw response available."
    }

    private func extractPayload(from result: MCPToolCallResult) -> RawJSONValue? {
        if let structuredContent = result.structuredContent {
            return structuredContent
        }

        for text in result.content?.compactMap(\.text) ?? [] {
            if let jsonValue = parseJSONString(text) {
                return jsonValue
            }
        }

        return nil
    }

    private func valueString(for key: String, in payload: RawJSONValue?) -> String? {
        guard let payload, let rawValue = findValue(for: key, in: payload) else {
            return nil
        }

        if let stringValue = rawValue.stringValue {
            return stringValue
        }
        if let doubleValue = rawValue.doubleValue {
            return formatNumber(doubleValue)
        }
        if let boolValue = rawValue.boolValue {
            return boolValue ? "true" : "false"
        }
        return rawValue.prettyPrintedString()
    }

    private func findValue(for key: String, in value: RawJSONValue) -> RawJSONValue? {
        switch value {
        case .object(let object):
            if let direct = object[key] {
                return direct
            }
            for nestedValue in object.values {
                if let found = findValue(for: key, in: nestedValue) {
                    return found
                }
            }
            return nil
        case .array(let array):
            for item in array {
                if let found = findValue(for: key, in: item) {
                    return found
                }
            }
            return nil
        default:
            return nil
        }
    }

    private func parseJSONString(_ text: String) -> RawJSONValue? {
        guard let data = text.data(using: .utf8),
              let jsonObject = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        return RawJSONValue(jsonObject)
    }

    private func formatNumber(_ number: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 4
        formatter.minimumFractionDigits = 0
        return formatter.string(from: NSNumber(value: number)) ?? String(number)
    }
}

private extension RawJSONValue {
    init(_ jsonObject: Any) {
        switch jsonObject {
        case let value as String:
            self = .string(value)
        case let value as NSNumber:
            if CFGetTypeID(value) == CFBooleanGetTypeID() {
                self = .bool(value.boolValue)
            } else {
                self = .number(value.doubleValue)
            }
        case let value as [String: Any]:
            self = .object(value.mapValues { RawJSONValue($0) })
        case let value as [Any]:
            self = .array(value.map { RawJSONValue($0) })
        default:
            self = .null
        }
    }
}
