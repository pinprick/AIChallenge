import Foundation
import Testing
@testable import APIClient

struct FileAssistantCommandTests {
    @Test func parserRecognizesFilesCommands() {
        let command = FileAssistantCommand.parse("/files find all usages of URLSession")

        #expect(command?.goal == "find all usages of URLSession")
        #expect(command?.commandPrefix == "/files")
        #expect(FileAssistantCommand.parse("/project update README based on current code")?.commandPrefix == "/project")
    }

    @Test func findUsagesScenarioUsesSearchAndReadTools() async {
        let handler = FileAssistantCommandHandler(mcpOrchestrator: FileAssistantMockMCPOrchestrator())

        let response = await handler.handle(
            command: FileAssistantCommand(
                originalText: "/files find all usages of URLSession",
                goal: "find all usages of URLSession",
                commandPrefix: "/files"
            ),
            client: FileAssistantMockLLMClient(),
            apiKey: nil,
            generationModel: "local-model"
        )

        #expect(response.result?.request.taskType == .findUsages)
        #expect(response.result?.searchResults.count == 2)
        #expect(response.result?.analyzedFiles.contains("APIClient/Networking/APIClient.swift") == true)
        #expect(response.trace.steps.contains(where: { $0.toolName == "search_in_files" }) == true)
        #expect(response.trace.steps.contains(where: { $0.toolName == "read_file" }) == true)
    }

    @Test func updateDocsScenarioWritesUpdatedReadme() async {
        let handler = FileAssistantCommandHandler(mcpOrchestrator: FileAssistantMockMCPOrchestrator())

        let response = await handler.handle(
            command: FileAssistantCommand(
                originalText: "/files update README networking module",
                goal: "update README networking module",
                commandPrefix: "/files"
            ),
            client: FileAssistantMockLLMClient(),
            apiKey: "test-key",
            generationModel: "gpt-test"
        )

        #expect(response.result?.request.taskType == .updateDocs)
        #expect(response.result?.editResult?.path == "APIClient/README.md")
        #expect(response.result?.editResult?.changeSummary.changeType == "updated")
        #expect(response.trace.steps.contains(where: { $0.toolName == "write_file" }) == true)
        #expect(response.text.contains("update docs from code"))
    }
}

private actor FileAssistantMockMCPOrchestrator: MCPOrchestrating {
    func refreshFromSettings() async -> MCPOrchestratorSnapshot { .empty }
    func snapshot() async -> MCPOrchestratorSnapshot { .empty }

    func availableTools() async -> [MCPToolDescriptor] {
        [
            MCPToolDescriptor(id: "list", serverID: UUID(), serverName: "Demo", name: "list_files", originalName: "list_files", description: nil, inputSchema: nil),
            MCPToolDescriptor(id: "read", serverID: UUID(), serverName: "Demo", name: "read_file", originalName: "read_file", description: nil, inputSchema: nil),
            MCPToolDescriptor(id: "search", serverID: UUID(), serverName: "Demo", name: "search_in_files", originalName: "search_in_files", description: nil, inputSchema: nil),
            MCPToolDescriptor(id: "diff", serverID: UUID(), serverName: "Demo", name: "generate_diff", originalName: "generate_diff", description: nil, inputSchema: nil),
            MCPToolDescriptor(id: "write", serverID: UUID(), serverName: "Demo", name: "write_file", originalName: "write_file", description: nil, inputSchema: nil)
        ]
    }

    func executeTool(namedPublicName: String, arguments: [String : RawJSONValue]) async throws -> MCPToolExecutionResult {
        let payload: RawJSONValue

        switch namedPublicName {
        case "search_in_files":
            payload = .object([
                "matches": .array([
                    .object([
                        "path": .string("APIClient/Networking/APIClient.swift"),
                        "line": .number(12),
                        "snippet": .string("let session = URLSession.shared"),
                        "matchKind": .string("reference")
                    ]),
                    .object([
                        "path": .string("APIClient/Networking/NetworkService.swift"),
                        "line": .number(38),
                        "snippet": .string("URLSession.shared.dataTask(with: request)"),
                        "matchKind": .string("call")
                    ])
                ])
            ])
        case "list_files":
            if arguments["extensions"]?.arrayValue?.contains(where: { $0.stringValue == ".swift" }) == true {
                payload = .object([
                    "files": .array([
                        .string("APIClient/Networking/APIClient.swift"),
                        .string("APIClient/Networking/NetworkService.swift"),
                        .string("APIClient/Networking/RequestBuilder.swift")
                    ])
                ])
            } else {
                payload = .object([
                    "files": .array([
                        .string("APIClient/README.md"),
                        .string("APIClient/APIClient/README_MCP.md")
                    ])
                ])
            }
        case "read_file":
            let path = arguments["path"]?.stringValue ?? ""
            if path.hasSuffix("README.md") {
                payload = .object([
                    "path": .string(path),
                    "content": .string("# Networking\n\nOld docs."),
                    "truncated": .bool(false)
                ])
            } else if path.hasSuffix("APIClient.swift") {
                payload = .object([
                    "path": .string(path),
                    "content": .string("public final class APIClient { public func send() async throws {} }"),
                    "truncated": .bool(false)
                ])
            } else if path.hasSuffix("NetworkService.swift") {
                payload = .object([
                    "path": .string(path),
                    "content": .string("public struct NetworkService { public func execute(request: URLRequest) {} }"),
                    "truncated": .bool(false)
                ])
            } else {
                payload = .object([
                    "path": .string(path),
                    "content": .string("public struct RequestBuilder { public func makeRequest() -> URLRequest {} }"),
                    "truncated": .bool(false)
                ])
            }
        case "generate_diff":
            payload = .object([
                "diff": .string("""
                --- a/APIClient/README.md
                +++ b/APIClient/README.md
                @@
                -Old docs.
                +Updated networking docs.
                """)
            ])
        case "write_file":
            payload = .object([
                "path": .string("APIClient/README.md"),
                "changeType": .string("updated")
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

private struct FileAssistantMockLLMClient: LLMClient {
    let capabilities = LLMCapabilities.openAI

    func send(request: LLMRequest) async throws -> LLMResponse {
        LLMResponse(
            text: """
            {
              "summary": "README синхронизирован с текущим networking кодом.",
              "updatedReadme": "# Networking\\n\\nUpdated networking docs.",
              "changes": [
                "Обновлено описание APIClient",
                "Добавлен актуальный обзор NetworkService"
              ]
            }
            """,
            usage: LLMUsage(inputTokens: 1, outputTokens: 1)
        )
    }

    func sendTools(request: LLMToolRequest) async throws -> LLMToolResponse {
        LLMToolResponse(responseID: "1", text: "", usage: LLMUsage(inputTokens: 0, outputTokens: 0), toolCalls: [])
    }

    func countInputTokens(request: LLMTokenCountRequest) async throws -> Int { 0 }
}
