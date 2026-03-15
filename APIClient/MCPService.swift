import Foundation

protocol MCPServicing: Sendable {
    func connectAndLoadTools(endpoint: String) async throws -> MCPConnectResult
    func callTool(
        endpoint: String,
        name: String,
        arguments: [String: RawJSONValue]
    ) async throws -> MCPToolCallResult
}

struct MCPConnectResult {
    let sessionID: String?
    let tools: [MCPToolDescriptor]
}

enum MCPServiceError: LocalizedError {
    case invalidEndpoint
    case invalidResponse
    case missingResponseData
    case sseDataLineNotFound
    case rpcError(JSONRPCError)

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "Invalid MCP endpoint URL."
        case .invalidResponse:
            return "Invalid HTTP response from MCP server."
        case .missingResponseData:
            return "MCP server response body is empty."
        case .sseDataLineNotFound:
            return "SSE response does not contain a data line."
        case .rpcError(let rpcError):
            return "MCP RPC error \(rpcError.code): \(rpcError.message)"
        }
    }
}

final class MCPService: MCPServicing, @unchecked Sendable {
    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private var sessionID: String?
    private var currentEndpointURL: URL?
    private var requestID: Int = 1

    init(session: URLSession = .shared) {
        self.session = session
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    func connectAndLoadTools(endpoint: String) async throws -> MCPConnectResult {
        guard let url = URL(string: endpoint) else {
            throw MCPServiceError.invalidEndpoint
        }

        resetSessionIfNeeded(for: url)
        debugLog("MCP endpoint: \(endpoint)")
        let initializeResult = try await initialize(url: url)
        debugLog("initialize response parsed: \(initializeResult.protocolVersion ?? "nil")")
        try await sendInitializedNotification(url: url)
        let tools = try await listTools(url: url)
        debugLog("tools parsed: \(tools.map(\.name))")
        return MCPConnectResult(sessionID: sessionID, tools: tools)
    }

    func callTool(
        endpoint: String,
        name: String,
        arguments: [String: RawJSONValue]
    ) async throws -> MCPToolCallResult {
        guard let url = URL(string: endpoint) else {
            throw MCPServiceError.invalidEndpoint
        }

        try await ensureSession(url: url)

        let request = JSONRPCRequest(
            id: nextRequestID(),
            method: "tools/call",
            params: MCPToolCallParams(name: name, arguments: arguments)
        )
        let payload = try await post(url: url, body: request, includeSessionID: true)
        debugLog("tools/call raw response: \(payload.raw)")
        let response = try decoder.decode(JSONRPCResponse<MCPToolCallResult>.self, from: payload.data)
        if let error = response.error {
            throw MCPServiceError.rpcError(error)
        }
        guard let result = response.result else {
            throw MCPServiceError.missingResponseData
        }
        return result
    }

    private func initialize(url: URL) async throws -> MCPInitializeResult {
        let request = JSONRPCRequest(
            id: nextRequestID(),
            method: "initialize",
            params: MCPInitializeParams(
                protocolVersion: "2025-03-26",
                capabilities: [:],
                clientInfo: MCPClientInfo(name: "MyIOSAgent", version: "1.0")
            )
        )
        debugLog("initialize request: \(try encodeToString(request))")
        let payload = try await post(url: url, body: request, includeSessionID: false)
        debugLog("initialize response raw: \(payload.raw)")
        debugLog("response headers: \(payload.headers)")
        if let headerSessionID = payload.header(named: "Mcp-Session-Id"), !headerSessionID.isEmpty {
            sessionID = headerSessionID
            debugLog("received Mcp-Session-Id: \(headerSessionID)")
        }

        let response = try decoder.decode(JSONRPCResponse<MCPInitializeResult>.self, from: payload.data)
        if let error = response.error {
            throw MCPServiceError.rpcError(error)
        }
        guard let result = response.result else {
            throw MCPServiceError.missingResponseData
        }
        return result
    }

    private func sendInitializedNotification(url: URL) async throws {
        let notification = JSONRPCRequest<EmptyObject>(id: nil, method: "notifications/initialized", params: nil)
        debugLog("notifications/initialized request: \(try encodeToString(notification))")
        _ = try await post(url: url, body: notification, includeSessionID: true)
    }

    private func listTools(url: URL) async throws -> [MCPToolDescriptor] {
        let request = JSONRPCRequest(id: nextRequestID(), method: "tools/list", params: EmptyObject())
        let payload = try await post(url: url, body: request, includeSessionID: true)
        debugLog("tools/list raw response: \(payload.raw)")
        let response = try decoder.decode(JSONRPCResponse<MCPToolsListResult>.self, from: payload.data)
        if let error = response.error {
            throw MCPServiceError.rpcError(error)
        }
        guard let tools = response.result?.tools else {
            return []
        }
        return tools
    }

    private func post<Body: Encodable>(
        url: URL,
        body: Body,
        includeSessionID: Bool
    ) async throws -> ParsedPayload {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if includeSessionID, let sessionID, !sessionID.isEmpty {
            request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        request.httpBody = try encoder.encode(body)

        let (responseData, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw MCPServiceError.invalidResponse
        }

        let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if contentType.contains("text/event-stream") {
            return try parseSSEPayload(data: responseData, response: httpResponse)
        }
        let raw = String(data: responseData, encoding: .utf8) ?? "<non-utf8>"
        return ParsedPayload(data: responseData, raw: raw, headers: httpResponse.allHeaderFields)
    }

    private func parseSSEPayload(data: Data, response: HTTPURLResponse) throws -> ParsedPayload {
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            throw MCPServiceError.missingResponseData
        }

        let dataLines = text
            .components(separatedBy: .newlines)
            .compactMap { line -> String? in
                guard line.hasPrefix("data:") else { return nil }
                return String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            }

        guard !dataLines.isEmpty else {
            throw MCPServiceError.sseDataLineNotFound
        }

        let jsonText = dataLines.joined(separator: "\n")
        guard let jsonData = jsonText.data(using: .utf8) else {
            throw MCPServiceError.missingResponseData
        }
        return ParsedPayload(data: jsonData, raw: text, headers: response.allHeaderFields)
    }

    private func encodeToString<T: Encodable>(_ value: T) throws -> String {
        let data = try encoder.encode(value)
        return String(data: data, encoding: .utf8) ?? "<non-utf8>"
    }

    private func debugLog(_ message: String) {
        print("🔌 MCP \(message)")
    }

    private func ensureSession(url: URL) async throws {
        resetSessionIfNeeded(for: url)
        guard sessionID == nil else { return }
        _ = try await initialize(url: url)
        try await sendInitializedNotification(url: url)
    }

    private func resetSessionIfNeeded(for url: URL) {
        guard currentEndpointURL != url else { return }
        currentEndpointURL = url
        sessionID = nil
        requestID = 1
    }

    private func nextRequestID() -> Int {
        defer { requestID += 1 }
        return requestID
    }
}

private struct ParsedPayload {
    let data: Data
    let raw: String
    let headers: [AnyHashable: Any]

    func header(named targetName: String) -> String? {
        for (key, value) in headers {
            let name = String(describing: key)
            if name.caseInsensitiveCompare(targetName) == .orderedSame {
                return String(describing: value)
            }
        }
        return nil
    }
}
