import Foundation
import Testing
@testable import APIClient

struct ProjectHelpCommandTests {
    @Test func parserRecognizesHelpCommandAndQuestion() {
        let command = ProjectHelpCommand.parse("/help где лежит логика RAG?")

        #expect(command?.query == "где лежит логика RAG?")
    }

    @Test func parserIgnoresSimilarButDifferentCommands() {
        #expect(ProjectHelpCommand.parse("/helper") == nil)
        #expect(ProjectHelpCommand.parse("help") == nil)
    }

    @Test func handlerBuildsOverviewFromRAGAndMCPContext() async {
        let ragService = MockRAGService()
        ragService.response = RAGSearchResponse(
            answer: nil,
            sources: [
                RAGGroundedSource(
                    source: "docs/project-architecture.md",
                    section: "RAG",
                    chunkID: "structured-1"
                )
            ],
            quotes: [],
            isInsufficientContext: false,
            bestScore: 0.82,
            query: "как устроен проект",
            rewrittenQuery: nil,
            retrieval: nil,
            results: [
                RAGSearchResult(
                    text: "RAG-сервер лежит в rag/app/. Индексация документов в rag/app/loaders.py.",
                    score: 0.82,
                    source: "docs/project-architecture.md",
                    title: "project-architecture.md",
                    section: "RAG",
                    chunkID: "structured-1",
                    strategy: .structured
                )
            ]
        )

        let mcp = MockMCPOrchestrator()
        let handler = ProjectHelpCommandHandler(ragService: ragService, mcpOrchestrator: mcp)
        let response = await handler.handle(
            command: ProjectHelpCommand(originalText: "/help", query: nil),
            client: MockLLMClient(),
            apiKey: nil,
            generationBackend: .cloud,
            generationModel: "test-model"
        )

        #expect(response.text.contains("`/help` отвечает"))
        #expect(response.text.contains("Project context: APIClient: main"))
        #expect(response.text.contains("docs/project-architecture.md"))
        #expect(response.snapshot?.results.count == 1)
    }
}

private final class MockRAGService: RAGServicing, @unchecked Sendable {
    var response = RAGSearchResponse(results: [])

    func health() async throws -> RAGHealthResponse {
        RAGHealthResponse(payload: [:])
    }

    func buildIndex(strategy: RAGStrategy, chunkSize: Int?, overlap: Int?) async throws -> RAGBuildIndexResponse {
        try JSONDecoder().decode(RAGBuildIndexResponse.self, from: Data("{}".utf8))
    }

    func compare() async throws -> RAGCompareResponse {
        try JSONDecoder().decode(RAGCompareResponse.self, from: Data("{}".utf8))
    }

    func search(request: RAGSearchRequest) async throws -> RAGSearchResponse {
        response
    }

    func compareRetrievalModes(request: CompareRetrievalRequest) async throws -> CompareRetrievalResponse? {
        nil
    }
}

private actor MockMCPOrchestrator: MCPOrchestrating {
    func refreshFromSettings() async -> MCPOrchestratorSnapshot {
        .empty
    }

    func snapshot() async -> MCPOrchestratorSnapshot {
        .empty
    }

    func availableTools() async -> [MCPToolDescriptor] {
        [
            MCPToolDescriptor(
                id: "tool-current-branch",
                serverID: UUID(),
                serverName: "Demo Server",
                name: "current_git_branch",
                originalName: "current_git_branch",
                description: nil,
                inputSchema: nil
            )
        ]
    }

    func executeTool(namedPublicName: String, arguments: [String : RawJSONValue]) async throws -> MCPToolExecutionResult {
        MCPToolExecutionResult(
            descriptor: MCPToolDescriptor(
                id: "tool-current-branch",
                serverID: UUID(),
                serverName: "Demo Server",
                name: namedPublicName,
                originalName: "current_git_branch",
                description: nil,
                inputSchema: nil
            ),
            result: MCPToolCallResult(
                content: nil,
                structuredContent: .object([
                    "repoName": .string("APIClient"),
                    "branch": .string("main")
                ]),
                isError: false
            ),
            durationMs: 1,
            serverName: "Demo Server"
        )
    }
}

private struct MockLLMClient: LLMClient {
    let capabilities = LLMCapabilities.localHTTP

    func send(request: LLMRequest) async throws -> LLMResponse {
        LLMResponse(
            text: #"{"answer":"RAG логика находится в rag/app/."}"#,
            usage: LLMUsage(inputTokens: 1, outputTokens: 1)
        )
    }

    func sendTools(request: LLMToolRequest) async throws -> LLMToolResponse {
        LLMToolResponse(responseID: "1", text: "", usage: LLMUsage(inputTokens: 0, outputTokens: 0), toolCalls: [])
    }

    func countInputTokens(request: LLMTokenCountRequest) async throws -> Int {
        0
    }
}
