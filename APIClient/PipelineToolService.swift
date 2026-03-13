import Foundation

protocol PipelineToolServicing {
    func search(endpoint: String, query: String, limit: Int) async throws -> SearchToolResponse
    func summarize(endpoint: String, text: String, maxSentences: Int) async throws -> SummarizeToolResponse
    func saveToFile(endpoint: String, filename: String, content: String) async throws -> SaveToFileToolResponse
}

enum PipelineToolServiceError: LocalizedError {
    case toolNotFound(String)

    var errorDescription: String? {
        switch self {
        case .toolNotFound(let toolName):
            return "Tool '\(toolName)' was not found on the MCP server."
        }
    }
}

private struct ResolvedPipelineTools {
    let search: String
    let summarize: String
    let saveToFile: String
}

final class PipelineToolService: PipelineToolServicing {
    private let mcpService: any MCPServicing
    private var resolvedToolsByEndpoint: [String: ResolvedPipelineTools] = [:]

    init(mcpService: any MCPServicing = MCPService()) {
        self.mcpService = mcpService
    }

    func search(endpoint: String, query: String, limit: Int) async throws -> SearchToolResponse {
        let tools = try await resolvedTools(endpoint: endpoint)
        let result = try await mcpService.callTool(
            endpoint: endpoint,
            name: tools.search,
            arguments: [
                "query": .string(query),
                "limit": .number(Double(limit))
            ]
        )
        return try result.decodedPayload(SearchToolResponse.self)
    }

    func summarize(endpoint: String, text: String, maxSentences: Int) async throws -> SummarizeToolResponse {
        let tools = try await resolvedTools(endpoint: endpoint)
        let result = try await mcpService.callTool(
            endpoint: endpoint,
            name: tools.summarize,
            arguments: [
                "text": .string(text),
                "max_sentences": .number(Double(maxSentences))
            ]
        )
        return try result.decodedPayload(SummarizeToolResponse.self)
    }

    func saveToFile(endpoint: String, filename: String, content: String) async throws -> SaveToFileToolResponse {
        let tools = try await resolvedTools(endpoint: endpoint)
        let result = try await mcpService.callTool(
            endpoint: endpoint,
            name: tools.saveToFile,
            arguments: [
                "filename": .string(filename),
                "content": .string(content)
            ]
        )
        return try result.decodedPayload(SaveToFileToolResponse.self)
    }

    private func resolvedTools(endpoint: String) async throws -> ResolvedPipelineTools {
        if let cached = resolvedToolsByEndpoint[endpoint] {
            return cached
        }

        let tools = try await mcpService.connectAndLoadTools(endpoint: endpoint).tools
        let resolved = ResolvedPipelineTools(
            search: try resolveToolName(canonicalName: "search", from: tools),
            summarize: try resolveToolName(canonicalName: "summarize", from: tools),
            saveToFile: try resolveToolName(canonicalName: "save_to_file", from: tools)
        )
        resolvedToolsByEndpoint[endpoint] = resolved
        return resolved
    }

    private func resolveToolName(canonicalName: String, from tools: [MCPToolDescriptor]) throws -> String {
        if let exact = tools.first(where: { normalizedToolName($0.name) == normalizedToolName(canonicalName) }) {
            return exact.name
        }

        if let partial = tools.first(where: { normalizedToolName($0.name).contains(normalizedToolName(canonicalName)) }) {
            return partial.name
        }

        throw PipelineToolServiceError.toolNotFound(canonicalName)
    }

    private func normalizedToolName(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "_")
            .lowercased()
    }
}
