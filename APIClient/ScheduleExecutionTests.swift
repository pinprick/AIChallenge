#if canImport(XCTest)
import XCTest
@testable import APIClient

final class ScheduleExecutionTests: XCTestCase {
    func testCityResolverResolvesNovosibirskInRussianAndEnglish() {
        let resolver = CityCoordinateResolver()

        XCTAssertEqual(resolver.resolveCity("Новосибирск"), CityCoordinate(latitude: 55.0415, longitude: 82.9346))
        XCTAssertEqual(resolver.resolveCity("Novosibirsk"), CityCoordinate(latitude: 55.0415, longitude: 82.9346))
    }

    func testCityResolverUnknownCityReturnsNil() {
        let resolver = CityCoordinateResolver()

        XCTAssertNil(resolver.resolveCity("Atlantis"))
    }

    func testScheduleActionExecutorCreatesWeatherTaskWithExpectedArguments() async {
        let mcp = MockMCPService()
        mcp.toolResults["create_weather_task"] = .success(
            MCPToolCallResult(
                content: nil,
                structuredContent: .object([
                    "taskId": .string("task_123"),
                    "status": .string("scheduled"),
                    "kind": .string("weather"),
                    "title": .string("Hourly weather forecast for Novosibirsk"),
                    "latitude": .number(55.0415),
                    "longitude": .number(82.9346),
                    "intervalMinutes": .number(60),
                    "nextRunAt": .string("2026-03-12T00:00:00Z")
                ]),
                isError: false
            )
        )
        let executor = ScheduleActionExecutor(
            mcpService: mcp,
            cityResolver: CityCoordinateResolver(),
            endpointProvider: { "http://localhost/mcp" }
        )

        let result = await executor.execute(
            scheduleResponse: makeWeatherScheduleResponse(city: "Novosibirsk", kind: .weather, intervalMinutes: 60),
            chatID: UUID()
        )

        guard case .success(let outcome) = result else {
            return XCTFail("Expected success, got \(result)")
        }
        XCTAssertEqual(outcome.binding?.taskID, "task_123")
        XCTAssertEqual(mcp.recordedCalls.count, 1)
        XCTAssertEqual(mcp.recordedCalls.first?.name, "create_weather_task")
        XCTAssertEqual(mcp.recordedCalls.first?.arguments["title"]?.stringValue, "Hourly weather forecast for Novosibirsk")
        XCTAssertEqual(mcp.recordedCalls.first?.arguments["latitude"]?.doubleValue, 55.0415)
        XCTAssertEqual(mcp.recordedCalls.first?.arguments["longitude"]?.doubleValue, 82.9346)
        XCTAssertEqual(mcp.recordedCalls.first?.arguments["interval_minutes"]?.doubleValue, 60)
    }

    func testScheduleActionExecutorFailsForUnsupportedKind() async {
        let mcp = MockMCPService()
        let executor = ScheduleActionExecutor(
            mcpService: mcp,
            cityResolver: CityCoordinateResolver(),
            endpointProvider: { "http://localhost/mcp" }
        )

        let result = await executor.execute(
            scheduleResponse: makeWeatherScheduleResponse(city: "Novosibirsk", kind: .summary, intervalMinutes: 60),
            chatID: UUID()
        )

        guard case .failure(let error as ScheduleActionExecutorError) = result else {
            return XCTFail("Expected unsupported kind failure")
        }
        XCTAssertEqual(error, .unsupportedKind("summary"))
        XCTAssertTrue(mcp.recordedCalls.isEmpty)
    }

    func testScheduleActionExecutorFailsForMissingCity() async {
        let mcp = MockMCPService()
        let executor = ScheduleActionExecutor(
            mcpService: mcp,
            cityResolver: CityCoordinateResolver(),
            endpointProvider: { "http://localhost/mcp" }
        )

        let response = ScheduleLLMResponse(
            intent: .createSchedule,
            assistantMessage: "Will do.",
            schedule: SchedulePayload(
                kind: .weather,
                title: "Weather",
                prompt: "Weather every hour",
                intervalMinutes: 60,
                runAt: nil,
                parameters: [:]
            )
        )

        let result = await executor.execute(scheduleResponse: response, chatID: UUID())

        guard case .failure(let error as ScheduleActionExecutorError) = result else {
            return XCTFail("Expected missing city failure")
        }
        XCTAssertEqual(error, .missingCity)
        XCTAssertTrue(mcp.recordedCalls.isEmpty)
    }

    func testPollingDeliversReadyResultToKnownChatAndAcksIt() async throws {
        let chatID = UUID()
        let store = InMemoryChatStore(chat: Chat(
            id: chatID,
            title: "Weather chat",
            scheduledTaskBindings: [
                ScheduledTaskBinding(
                    taskID: "task_123",
                    chatID: chatID,
                    kind: .weather,
                    title: "Hourly weather forecast for Novosibirsk",
                    createdAt: Date()
                )
            ]
        ))
        let mcp = MockMCPService()
        mcp.toolResults["list_ready_task_results"] = .success(
            MCPToolCallResult(
                content: nil,
                structuredContent: .object([
                    "results": .array([
                        .object([
                            "resultId": .string("res_001"),
                            "taskId": .string("task_123"),
                            "readyAt": .string("2026-03-12T01:00:00Z"),
                            "summary": .string("Novosibirsk: -6C, cloudy"),
                            "payload": .object([:]),
                            "deliveryStatus": .string("pending")
                        ])
                    ])
                ]),
                isError: false
            )
        )
        mcp.toolResults["ack_task_results"] = .success(
            MCPToolCallResult(content: nil, structuredContent: .object([:]), isError: false)
        )
        let poller = ScheduledTaskPollingService(
            store: store,
            mcpService: mcp,
            endpointProvider: { "http://localhost/mcp" },
            notificationCenter: .default,
            pollInterval: 60
        )

        await poller.pollOnce()

        let updated = try store.loadChat(id: chatID)
        XCTAssertTrue(updated.messages.contains(where: { $0.content == "Novosibirsk: -6C, cloudy" }))
        XCTAssertTrue(updated.deliveredResultIDs.contains("res_001"))
        XCTAssertFalse(updated.pendingAckResultIDs.contains("res_001"))
        XCTAssertEqual(mcp.recordedCalls.map(\.name), ["list_ready_task_results", "ack_task_results"])
    }

    func testPollingDoesNotAckUnknownTaskID() async throws {
        let chatID = UUID()
        let store = InMemoryChatStore(chat: Chat(id: chatID, title: "Other chat"))
        let mcp = MockMCPService()
        mcp.toolResults["list_ready_task_results"] = .success(
            MCPToolCallResult(
                content: nil,
                structuredContent: .array([
                    .object([
                        "resultId": .string("res_404"),
                        "taskId": .string("unknown_task"),
                        "readyAt": .string("2026-03-12T01:00:00Z"),
                        "summary": .string("Unknown task result"),
                        "payload": .object([:]),
                        "deliveryStatus": .string("pending")
                    ])
                ]),
                isError: false
            )
        )
        let poller = ScheduledTaskPollingService(
            store: store,
            mcpService: mcp,
            endpointProvider: { "http://localhost/mcp" },
            notificationCenter: .default,
            pollInterval: 60
        )

        await poller.pollOnce()

        let updated = try store.loadChat(id: chatID)
        XCTAssertTrue(updated.messages.isEmpty)
        XCTAssertEqual(mcp.recordedCalls.map(\.name), ["list_ready_task_results"])
    }

    private func makeWeatherScheduleResponse(
        city: String,
        kind: ScheduleKind,
        intervalMinutes: Int
    ) -> ScheduleLLMResponse {
        ScheduleLLMResponse(
            intent: .createSchedule,
            assistantMessage: "Will schedule weather updates.",
            schedule: SchedulePayload(
                kind: kind,
                title: "Hourly weather forecast for Novosibirsk",
                prompt: "Сообщай мне каждый час прогноз погоды для Новосибирска",
                intervalMinutes: intervalMinutes,
                runAt: nil,
                parameters: ["city": .string(city)]
            )
        )
    }
}

private final class MockMCPService: MCPServicing {
    struct RecordedCall {
        let name: String
        let arguments: [String: RawJSONValue]
    }

    var toolResults: [String: Result<MCPToolCallResult, Error>] = [:]
    private(set) var recordedCalls: [RecordedCall] = []

    func connectAndLoadTools(endpoint: String) async throws -> MCPConnectResult {
        MCPConnectResult(sessionID: "session", tools: [])
    }

    func callTool(
        endpoint: String,
        name: String,
        arguments: [String: RawJSONValue]
    ) async throws -> MCPToolCallResult {
        recordedCalls.append(RecordedCall(name: name, arguments: arguments))
        if let result = toolResults[name] {
            return try result.get()
        }
        throw MCPToolDecodingError.missingPayload
    }
}

private final class InMemoryChatStore: ChatStoreProtocol {
    private var chats: [UUID: Chat]

    init(chat: Chat) {
        self.chats = [chat.id: chat]
    }

    func createChat(systemInstructions: String, projectId: UUID?) throws -> Chat {
        let chat = Chat(systemInstructions: systemInstructions, projectId: projectId)
        chats[chat.id] = chat
        return chat
    }

    func loadChats() throws -> [ChatSummary] {
        chats.values.map { ChatSummary(chat: $0) }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func loadChat(id: UUID) throws -> Chat {
        guard let chat = chats[id] else {
            throw NSError(domain: "InMemoryChatStore", code: 404)
        }
        return chat
    }

    func save(chat: Chat) throws {
        chats[chat.id] = chat
    }

    func deleteChat(id: UUID) async throws {
        chats.removeValue(forKey: id)
    }
}
#endif
