import Foundation
import Testing
@testable import APIClient

struct PipelineRunnerTests {
    @Test func runnerPassesOutputsBetweenSteps() async throws {
        let mcpService = MockPipelineMCPService()
        mcpService.availableTools = [
            MCPToolDescriptor(id: nil, serverID: nil, serverName: nil, name: "search", originalName: nil, description: nil, inputSchema: nil),
            MCPToolDescriptor(id: nil, serverID: nil, serverName: nil, name: "summarize", originalName: nil, description: nil, inputSchema: nil),
            MCPToolDescriptor(id: nil, serverID: nil, serverName: nil, name: "save_to_file", originalName: nil, description: nil, inputSchema: nil)
        ]
        mcpService.toolResults = [
            "search": .success(
                MCPToolCallResult(
                    content: nil,
                    structuredContent: .object([
                        "query": .string("Swift structured concurrency"),
                        "count": .number(2),
                        "items": .array([
                            .object([
                                "title": .string("Task groups"),
                                "snippet": .string("Structured concurrency organizes async tasks.")
                            ])
                        ]),
                        "text": .string("Structured concurrency organizes child tasks and cancellation.")
                    ]),
                    isError: false
                )
            ),
            "summarize": .success(
                MCPToolCallResult(
                    content: nil,
                    structuredContent: .object([
                        "summary": .string("Structured concurrency organizes child tasks and propagates cancellation."),
                        "originalLength": .number(64),
                        "summaryLength": .number(77),
                        "sentenceCount": .number(1),
                        "usedSentences": .number(1)
                    ]),
                    isError: false
                )
            ),
            "save_to_file": .success(
                MCPToolCallResult(
                    content: nil,
                    structuredContent: .object([
                        "filename": .string("swift_structured_concurrency_summary.txt"),
                        "path": .string("/tmp/swift_structured_concurrency_summary.txt"),
                        "bytesWritten": .number(77)
                    ]),
                    isError: false
                )
            )
        ]

        let runner = PipelineRunner(
            toolService: PipelineToolService(mcpService: mcpService),
            endpointProvider: { "http://localhost:8080/mcp" }
        )

        let result = try await runner.run(query: "Swift structured concurrency")

        #expect(mcpService.calls.count == 3)
        #expect(mcpService.calls[0].name == "search")
        #expect(mcpService.calls[0].arguments["query"]?.stringValue == "Swift structured concurrency")
        #expect(mcpService.calls[1].name == "summarize")
        #expect(mcpService.calls[1].arguments["text"]?.stringValue == "Structured concurrency organizes child tasks and cancellation.")
        #expect(mcpService.calls[1].arguments["max_sentences"]?.doubleValue == 3)
        #expect(mcpService.calls[2].name == "save_to_file")
        #expect(mcpService.calls[2].arguments["content"]?.stringValue == "Structured concurrency organizes child tasks and propagates cancellation.")
        #expect(mcpService.calls[2].arguments["filename"]?.stringValue == "swift_structured_concurrency_summary.txt")
        #expect(result.context.summaryText == "Structured concurrency organizes child tasks and propagates cancellation.")
        #expect(result.context.savedFilePath == "/tmp/swift_structured_concurrency_summary.txt")
        #expect(result.logs.map(\.status) == [.success, .success, .success])
    }

    @Test func runnerRejectsEmptyQuery() async {
        let runner = PipelineRunner(
            toolService: PipelineToolService(mcpService: MockPipelineMCPService()),
            endpointProvider: { "http://localhost:8080/mcp" }
        )

        do {
            _ = try await runner.run(query: "   ")
            Issue.record("Expected empty query to fail.")
        } catch {
            #expect(error is PipelineRunnerError)
            #expect((error as? PipelineRunnerError) == .emptyQuery)
        }
    }
}

private final class MockPipelineMCPService: MCPServicing {
    struct Call {
        let endpoint: String
        let name: String
        let arguments: [String: RawJSONValue]
    }

    var availableTools: [MCPToolDescriptor] = []
    var toolResults: [String: Result<MCPToolCallResult, Error>] = [:]
    var calls: [Call] = []

    func connectAndLoadTools(endpoint: String) async throws -> MCPConnectResult {
        MCPConnectResult(sessionID: "session", tools: availableTools)
    }

    func callTool(
        endpoint: String,
        name: String,
        arguments: [String : RawJSONValue]
    ) async throws -> MCPToolCallResult {
        calls.append(Call(endpoint: endpoint, name: name, arguments: arguments))
        if let result = toolResults[name] {
            return try result.get()
        }
        throw MCPToolDecodingError.missingPayload
    }
}
