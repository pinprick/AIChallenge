import Foundation
import Testing
@testable import APIClient

struct SupportAssistantServiceTests {
    @Test func promptBuilderMarksMissingContextAndIncludesDocs() {
        let builder = SupportPromptBuilder()
        let request = SupportRequest(
            userId: "u1",
            ticketId: "t1",
            question: "Почему не работает авторизация?"
        )
        let context = SupportContext(
            user: nil,
            ticket: nil,
            ticketMatchesUser: nil,
            ragChunks: [
                RAGSearchResult(
                    text: "Проверьте, не истекла ли сессия и доступен ли auth backend.",
                    score: 0.88,
                    source: "docs/faq.md",
                    title: "FAQ",
                    section: "Авторизация",
                    chunkID: "faq-1",
                    strategy: .structured
                )
            ],
            warnings: ["Ticket context is unavailable."],
            ragDebugSnapshot: nil
        )

        let prompt = builder.build(request: request, context: context, conversation: [])

        #expect(prompt.systemInstructions.contains("AI-ассистент поддержки пользователей"))
        #expect(prompt.userPrompt.contains("[USER CONTEXT]\nUser context is unavailable."))
        #expect(prompt.userPrompt.contains("[TICKET CONTEXT]\nTicket context is unavailable."))
        #expect(prompt.userPrompt.contains("[CONSISTENCY CHECK]"))
        #expect(prompt.userPrompt.contains("[KNOWLEDGE BASE CONTEXT]"))
        #expect(prompt.userPrompt.contains("docs/faq.md"))
        #expect(prompt.userPrompt.contains("Ticket context is unavailable."))
    }

    @Test func serviceContinuesWithPartialContextFailures() async throws {
        let service = SupportAssistantService(
            ragService: SupportMockRAGService(error: RAGServiceError.transport(URLError(.notConnectedToInternet))),
            mcpOrchestrator: SupportMockMCPOrchestrator(),
            client: SupportMockLLMClient()
        )

        let result = try await service.answer(
            request: SupportRequest(
                userId: "u1",
                ticketId: "t404",
                question: "Почему не работает авторизация?"
            ),
            conversation: [],
            apiKey: nil
        )

        #expect(result.answer == "Скорее всего, проблема связана с авторизацией токена. Проверьте повторный вход и статус аккаунта.")
        #expect(result.debugInfo.context.user?.requestedUserId == "u1")
        #expect(result.debugInfo.context.ticket == nil)
        #expect(result.debugInfo.context.warnings.contains { $0.contains("ticket") })
        #expect(result.debugInfo.context.warnings.contains { $0.contains("RAG retrieval failed") })
        #expect(result.debugInfo.trace.steps.count >= 2)
    }

    @Test func serviceValidatesRequiredFields() async {
        let service = SupportAssistantService(
            ragService: SupportMockRAGService(),
            mcpOrchestrator: SupportMockMCPOrchestrator(),
            client: SupportMockLLMClient()
        )

        await #expect(throws: SupportAssistantError.emptyUserId) {
            _ = try await service.answer(
                request: SupportRequest(userId: " ", ticketId: "t1", question: "help"),
                conversation: [],
                apiKey: nil
            )
        }
    }
}

private final class SupportMockRAGService: RAGServicing, @unchecked Sendable {
    let response: RAGSearchResponse
    let error: Error?

    init(response: RAGSearchResponse = RAGSearchResponse(results: []), error: Error? = nil) {
        self.response = response
        self.error = error
    }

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
        if let error {
            throw error
        }
        return response
    }

    func compareRetrievalModes(request: CompareRetrievalRequest) async throws -> CompareRetrievalResponse? {
        nil
    }
}

private actor SupportMockMCPOrchestrator: MCPOrchestrating {
    func refreshFromSettings() async -> MCPOrchestratorSnapshot {
        .empty
    }

    func snapshot() async -> MCPOrchestratorSnapshot {
        .empty
    }

    func availableTools() async -> [MCPToolDescriptor] {
        [
            MCPToolDescriptor(
                id: "support-context-tool",
                serverID: UUID(),
                serverName: "CRM MCP",
                name: "get_support_context",
                originalName: "get_support_context",
                description: nil,
                inputSchema: nil
            ),
            MCPToolDescriptor(
                id: "user-tool",
                serverID: UUID(),
                serverName: "CRM MCP",
                name: "get_user_by_id",
                originalName: "get_user_by_id",
                description: nil,
                inputSchema: nil
            ),
            MCPToolDescriptor(
                id: "ticket-tool",
                serverID: UUID(),
                serverName: "CRM MCP",
                name: "get_ticket_by_id",
                originalName: "get_ticket_by_id",
                description: nil,
                inputSchema: nil
            )
        ]
    }

    func executeTool(namedPublicName: String, arguments: [String : RawJSONValue]) async throws -> MCPToolExecutionResult {
        if namedPublicName == "get_support_context" {
            return MCPToolExecutionResult(
                descriptor: MCPToolDescriptor(
                    id: "support-context-tool",
                    serverID: UUID(),
                    serverName: "CRM MCP",
                    name: namedPublicName,
                    originalName: namedPublicName,
                    description: nil,
                    inputSchema: nil
                ),
                result: MCPToolCallResult(
                    content: nil,
                    structuredContent: .object([
                        "user": .object([
                            "id": .string("u1"),
                            "plan": .string("pro"),
                            "accountStatus": .string("active")
                        ]),
                        "ticket": .null,
                        "consistency": .object([
                            "ticketMatchesUser": .null
                        ]),
                        "warnings": .array([
                            .string("ticket 't404' not found")
                        ])
                    ]),
                    isError: false
                ),
                durationMs: 5,
                serverName: "CRM MCP"
            )
        }

        let requestedID = arguments["id"]?.stringValue ?? arguments["user_id"]?.stringValue ?? arguments["ticket_id"]?.stringValue ?? ""
        return MCPToolExecutionResult(
            descriptor: MCPToolDescriptor(
                id: "user-tool",
                serverID: UUID(),
                serverName: "CRM MCP",
                name: namedPublicName,
                originalName: namedPublicName,
                description: nil,
                inputSchema: nil
            ),
            result: MCPToolCallResult(
                content: nil,
                structuredContent: .object([
                    "id": .string(requestedID),
                    "plan": .string("pro"),
                    "status": .string("active")
                ]),
                isError: false
            ),
            durationMs: 5,
            serverName: "CRM MCP"
        )
    }
}

private struct SupportMockLLMClient: LLMClient {
    let capabilities = LLMCapabilities.localHTTP

    func send(request: LLMRequest) async throws -> LLMResponse {
        LLMResponse(
            text: "Скорее всего, проблема связана с авторизацией токена. Проверьте повторный вход и статус аккаунта.",
            usage: LLMUsage(inputTokens: 12, outputTokens: 16)
        )
    }

    func sendTools(request: LLMToolRequest) async throws -> LLMToolResponse {
        LLMToolResponse(
            responseID: "support",
            text: "",
            usage: LLMUsage(inputTokens: 0, outputTokens: 0),
            toolCalls: []
        )
    }

    func countInputTokens(request: LLMTokenCountRequest) async throws -> Int {
        0
    }
}
