import Foundation
import Testing
@testable import APIClient

struct CodeReviewCommandTests {
    @Test func parserRecognizesReviewCommand() {
        let command = CodeReviewCommand.parse("/review проверь архитектурные риски")

        #expect(command?.focus == "проверь архитектурные риски")
    }

    @Test func parserIgnoresSimilarCommands() {
        #expect(CodeReviewCommand.parse("/reviewer") == nil)
        #expect(CodeReviewCommand.parse("review") == nil)
    }

    @Test func handlerBuildsReviewFromGitMCPRAGAndLLM() async {
        let ragService = ReviewMockRAGService()
        ragService.responses = [
            RAGSearchResponse(
                results: [
                    RAGSearchResult(
                        text: "Docs say repository operations should stay in dedicated services.",
                        score: 0.92,
                        source: "docs/project-architecture.md",
                        title: "project-architecture",
                        section: "Services",
                        chunkID: "docs-1",
                        strategy: .structured
                    )
                ]
            ),
            RAGSearchResponse(
                results: [
                    RAGSearchResult(
                        text: "ChatAgent handles special commands before the normal chat flow.",
                        score: 0.88,
                        source: "APIClient/APIClient/ChatAgent.swift",
                        title: "ChatAgent.swift",
                        section: "send",
                        chunkID: "code-1",
                        strategy: .structured
                    )
                ]
            )
        ]

        let mcp = ReviewMockMCPOrchestrator()
        let handler = CodeReviewCommandHandler(ragService: ragService, mcpOrchestrator: mcp)

        let response = await handler.handle(
            command: CodeReviewCommand(originalText: "/review", focus: nil),
            client: ReviewMockLLMClient(),
            apiKey: nil,
            generationModel: "local-model"
        )

        #expect(response.result?.branch == "main")
        #expect(response.result?.changedFiles.contains("APIClient/ChatAgent.swift") == true)
        #expect(response.text.contains("Potential Bugs"))
        #expect(response.ragContext?.contains("KNOWLEDGE BASE CONTEXT") == true)
    }
}

private final class ReviewMockRAGService: RAGServicing, @unchecked Sendable {
    var responses: [RAGSearchResponse] = []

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
        if responses.isEmpty {
            return RAGSearchResponse(results: [])
        }
        return responses.removeFirst()
    }

    func compareRetrievalModes(request: CompareRetrievalRequest) async throws -> CompareRetrievalResponse? {
        nil
    }
}

private actor ReviewMockMCPOrchestrator: MCPOrchestrating {
    func refreshFromSettings() async -> MCPOrchestratorSnapshot {
        .empty
    }

    func snapshot() async -> MCPOrchestratorSnapshot {
        .empty
    }

    func availableTools() async -> [MCPToolDescriptor] {
        [
            MCPToolDescriptor(id: "branch", serverID: UUID(), serverName: "Demo", name: "current_git_branch", originalName: "current_git_branch", description: nil, inputSchema: nil),
            MCPToolDescriptor(id: "summary", serverID: UUID(), serverName: "Demo", name: "git_diff_summary", originalName: "git_diff_summary", description: nil, inputSchema: nil),
            MCPToolDescriptor(id: "diff", serverID: UUID(), serverName: "Demo", name: "git_diff", originalName: "git_diff", description: nil, inputSchema: nil),
            MCPToolDescriptor(id: "changed", serverID: UUID(), serverName: "Demo", name: "git_changed_files", originalName: "git_changed_files", description: nil, inputSchema: nil),
            MCPToolDescriptor(id: "read", serverID: UUID(), serverName: "Demo", name: "read_project_file", originalName: "read_project_file", description: nil, inputSchema: nil)
        ]
    }

    func executeTool(namedPublicName: String, arguments: [String : RawJSONValue]) async throws -> MCPToolExecutionResult {
        let payload: RawJSONValue
        switch namedPublicName {
        case "current_git_branch":
            payload = .object([
                "repoName": .string("APIClient"),
                "branch": .string("main")
            ])
        case "git_diff_summary":
            payload = .object([
                "repoPath": .string("/tmp/APIClient"),
                "branch": .string("main"),
                "status": .array([.string("M  APIClient/ChatAgent.swift")]),
                "diffStat": .array([.string(" APIClient/ChatAgent.swift | 12 ++++++++++--")]),
                "hasChanges": .bool(true)
            ])
        case "git_diff":
            payload = .object([
                "repoPath": .string("/tmp/APIClient"),
                "branch": .string("main"),
                "diff": .string("""
                diff --git a/APIClient/ChatAgent.swift b/APIClient/ChatAgent.swift
                + if let reviewCommand = CodeReviewCommand.parse(trimmed) { ... }
                """),
                "truncated": .bool(false),
                "changedFiles": .array([.string("APIClient/ChatAgent.swift")]),
                "untrackedFiles": .array([]),
                "hasChanges": .bool(true)
            ])
        case "git_changed_files":
            payload = .object([
                "repoPath": .string("/tmp/APIClient"),
                "branch": .string("main"),
                "count": .number(1),
                "files": .array([
                    .object([
                        "path": .string("APIClient/ChatAgent.swift"),
                        "status": .string("M")
                    ])
                ]),
                "paths": .array([.string("APIClient/ChatAgent.swift")]),
                "truncated": .bool(false),
                "hasChanges": .bool(true)
            ])
        case "read_project_file":
            payload = .object([
                "path": .string("APIClient/ChatAgent.swift"),
                "size": .number(120),
                "content": .string("func send(userText: String) async throws -> AgentResponse { }"),
                "truncated": .bool(false)
            ])
        default:
            payload = .object([:])
        }

        return MCPToolExecutionResult(
            descriptor: MCPToolDescriptor(
                id: namedPublicName,
                serverID: UUID(),
                serverName: "Demo",
                name: namedPublicName,
                originalName: namedPublicName,
                description: nil,
                inputSchema: nil
            ),
            result: MCPToolCallResult(content: nil, structuredContent: payload, isError: false),
            durationMs: 1,
            serverName: "Demo"
        )
    }
}

private struct ReviewMockLLMClient: LLMClient {
    let capabilities = LLMCapabilities.localHTTP

    func send(request: LLMRequest) async throws -> LLMResponse {
        LLMResponse(
            text: """
            {
              "summary": "Команда /review аккуратно встроена в чат и использует существующие MCP/RAG слои.",
              "bugs": [
                {
                  "id": "bug-1",
                  "severity": "medium",
                  "file": "APIClient/ChatAgent.swift",
                  "title": "Нужно следить за fallback при отсутствии diff",
                  "explanation": "Если diff пустой для untracked файлов, review должен опираться на changed files и file contents.",
                  "recommendation": "Сохранять graceful degradation и отдельно учитывать untracked files."
                }
              ],
              "architectureIssues": [],
              "recommendations": [
                {
                  "id": "rec-1",
                  "severity": "low",
                  "file": null,
                  "title": "Добавить share flow",
                  "explanation": "Итог review полезно переиспользовать вне чата.",
                  "recommendation": "Экспортировать markdown во временный файл и открывать system share sheet."
                }
              ]
            }
            """,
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
