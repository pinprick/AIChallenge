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

struct MCPToolDescriptor: Codable {
    let name: String
    let description: String?
    let inputSchema: RawJSONValue?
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
}

