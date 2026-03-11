import Foundation

struct JSONRPCRequest<Params: Encodable>: Encodable {
    let jsonrpc: String = "2.0"
    let id: Int?
    let method: String
    let params: Params?
}

struct JSONRPCResponse<ResultType: Decodable>: Decodable {
    let jsonrpc: String
    let id: Int?
    let result: ResultType?
    let error: JSONRPCError?
}

struct JSONRPCError: Decodable, Error {
    let code: Int
    let message: String
}

struct EmptyObject: Codable {}

struct MCPInitializeParams: Codable {
    let protocolVersion: String
    let capabilities: [String: RawJSONValue]
    let clientInfo: MCPClientInfo
}

struct MCPClientInfo: Codable {
    let name: String
    let version: String
}

struct MCPInitializeResult: Codable {
    let protocolVersion: String?
    let capabilities: [String: RawJSONValue]?
    let serverInfo: MCPServerInfo?
}

struct MCPServerInfo: Codable {
    let name: String?
    let version: String?
}

struct MCPToolsListResult: Codable {
    let tools: [MCPToolDescriptor]
}

struct MCPToolCallParams: Codable {
    let name: String
    let arguments: [String: RawJSONValue]
}

struct MCPToolCallResult: Codable {
    let content: [MCPToolContent]?
    let structuredContent: RawJSONValue?
    let isError: Bool?
}

struct MCPToolContent: Codable {
    let type: String?
    let text: String?
}

struct MCPToolDescriptor: Codable {
    let name: String
    let description: String?
    let inputSchema: RawJSONValue?
}

enum MCPToolDecodingError: LocalizedError {
    case missingPayload
    case invalidPayload

    var errorDescription: String? {
        switch self {
        case .missingPayload:
            return "MCP tool response did not contain a decodable payload."
        case .invalidPayload:
            return "MCP tool response payload has invalid format."
        }
    }
}

enum RawJSONValue: Codable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: RawJSONValue])
    case array([RawJSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let object = try? container.decode([String: RawJSONValue].self) {
            self = .object(object)
        } else if let array = try? container.decode([RawJSONValue].self) {
            self = .array(array)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported JSON value"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value):
            try container.encode(value)
        case .number(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .null:
            try container.encodeNil()
        }
    }

    var objectValue: [String: RawJSONValue]? {
        guard case .object(let value) = self else { return nil }
        return value
    }

    var arrayValue: [RawJSONValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }

    var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    var doubleValue: Double? {
        switch self {
        case .number(let value):
            return value
        case .string(let value):
            return Double(value)
        default:
            return nil
        }
    }

    var boolValue: Bool? {
        guard case .bool(let value) = self else { return nil }
        return value
    }

    func foundationValue() -> Any {
        switch self {
        case .string(let value):
            return value
        case .number(let value):
            return value
        case .bool(let value):
            return value
        case .object(let value):
            return value.mapValues { $0.foundationValue() }
        case .array(let value):
            return value.map { $0.foundationValue() }
        case .null:
            return NSNull()
        }
    }

    func prettyPrintedString() -> String? {
        guard JSONSerialization.isValidJSONObject(foundationValue()) else {
            return stringValue
        }

        do {
            let data = try JSONSerialization.data(
                withJSONObject: foundationValue(),
                options: [.prettyPrinted, .sortedKeys]
            )
            return String(data: data, encoding: .utf8)
        } catch {
            return stringValue
        }
    }

    func jsonData() throws -> Data {
        switch self {
        case .string(let value):
            guard let data = value.data(using: .utf8) else {
                throw MCPToolDecodingError.invalidPayload
            }
            return data
        default:
            guard JSONSerialization.isValidJSONObject(foundationValue()) else {
                throw MCPToolDecodingError.invalidPayload
            }
            return try JSONSerialization.data(withJSONObject: foundationValue(), options: [])
        }
    }
}

extension MCPToolCallResult {
    func decodedPayload<T: Decodable>(_ type: T.Type, decoder: JSONDecoder = JSONDecoder()) throws -> T {
        if let structuredContent {
            let data = try structuredContent.jsonData()
            if let decoded = try? decoder.decode(T.self, from: data) {
                return decoded
            }
        }

        for text in content?.compactMap(\.text) ?? [] {
            guard let data = text.data(using: .utf8) else { continue }
            if let decoded = try? decoder.decode(T.self, from: data) {
                return decoded
            }
        }

        throw MCPToolDecodingError.missingPayload
    }
}
