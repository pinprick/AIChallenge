import Foundation

extension Notification.Name {
    static let scheduledTaskBindingsChanged = Notification.Name("scheduledTaskBindingsChanged")
}

struct CityCoordinate: Equatable {
    let latitude: Double
    let longitude: Double
}

protocol CityCoordinateResolving {
    func resolveCity(_ city: String) -> CityCoordinate?
}

struct CityCoordinateResolver: CityCoordinateResolving {
    private let knownCities: [String: CityCoordinate] = [
        "moscow": CityCoordinate(latitude: 55.7558, longitude: 37.6176),
        "москва": CityCoordinate(latitude: 55.7558, longitude: 37.6176),
        "berlin": CityCoordinate(latitude: 52.5200, longitude: 13.4050),
        "берлин": CityCoordinate(latitude: 52.5200, longitude: 13.4050),
        "london": CityCoordinate(latitude: 51.5074, longitude: -0.1278),
        "лондон": CityCoordinate(latitude: 51.5074, longitude: -0.1278),
        "tokyo": CityCoordinate(latitude: 35.6762, longitude: 139.6503),
        "токио": CityCoordinate(latitude: 35.6762, longitude: 139.6503),
        "new york": CityCoordinate(latitude: 40.7128, longitude: -74.0060),
        "new york city": CityCoordinate(latitude: 40.7128, longitude: -74.0060),
        "нью-йорк": CityCoordinate(latitude: 40.7128, longitude: -74.0060),
        "новосибирск": CityCoordinate(latitude: 55.0415, longitude: 82.9346),
        "novosibirsk": CityCoordinate(latitude: 55.0415, longitude: 82.9346)
    ]

    func resolveCity(_ city: String) -> CityCoordinate? {
        let normalized = city
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
        return knownCities[normalized]
    }
}

struct WeatherTaskCreationResult: Decodable {
    let taskId: String
    let status: String
    let kind: String?
    let title: String?
    let latitude: Double?
    let longitude: Double?
    let intervalMinutes: Int?
    let nextRunAt: String?

    private enum CodingKeys: String, CodingKey {
        case taskId
        case task_id
        case status
        case kind
        case title
        case latitude
        case longitude
        case intervalMinutes
        case interval_minutes
        case nextRunAt
        case next_run_at
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        taskId = try container.decodeIfPresent(String.self, forKey: .taskId)
            ?? container.decode(String.self, forKey: .task_id)
        status = try container.decode(String.self, forKey: .status)
        kind = try container.decodeIfPresent(String.self, forKey: .kind)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
        intervalMinutes = try container.decodeIfPresent(Int.self, forKey: .intervalMinutes)
            ?? container.decodeIfPresent(Int.self, forKey: .interval_minutes)
        nextRunAt = try container.decodeIfPresent(String.self, forKey: .nextRunAt)
            ?? container.decodeIfPresent(String.self, forKey: .next_run_at)
    }
}

struct ReadyScheduledTaskResult: Decodable {
    let resultId: String
    let taskId: String
    let readyAt: String?
    let summary: String
    let payload: RawJSONValue?
    let deliveryStatus: String?

    private enum CodingKeys: String, CodingKey {
        case resultId
        case result_id
        case taskId
        case task_id
        case readyAt
        case ready_at
        case summary
        case payload
        case deliveryStatus
        case delivery_status
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        resultId = try container.decodeIfPresent(String.self, forKey: .resultId)
            ?? container.decode(String.self, forKey: .result_id)
        taskId = try container.decodeIfPresent(String.self, forKey: .taskId)
            ?? container.decode(String.self, forKey: .task_id)
        readyAt = try container.decodeIfPresent(String.self, forKey: .readyAt)
            ?? container.decodeIfPresent(String.self, forKey: .ready_at)
        summary = try container.decode(String.self, forKey: .summary)
        payload = try container.decodeIfPresent(RawJSONValue.self, forKey: .payload)
        deliveryStatus = try container.decodeIfPresent(String.self, forKey: .deliveryStatus)
            ?? container.decodeIfPresent(String.self, forKey: .delivery_status)
    }
}

struct ScheduledTaskBinding: Codable, Equatable, Identifiable {
    var id: String { taskID }
    let taskID: String
    let chatID: UUID
    let kind: ScheduleKind
    let title: String
    let createdAt: Date
}

enum ScheduleActionExecutorError: LocalizedError, Equatable {
    case notCreateSchedule
    case unsupportedKind(String)
    case missingInterval
    case missingCity
    case cityNotFound(String)

    var errorDescription: String? {
        switch self {
        case .notCreateSchedule:
            return "Schedule response does not request task creation."
        case .unsupportedKind(let kind):
            return "Schedule kind '\(kind)' is not supported yet."
        case .missingInterval:
            return "Schedule response is missing intervalMinutes."
        case .missingCity:
            return "Could not determine city for weather schedule."
        case .cityNotFound(let city):
            return "City '\(city)' is not supported by the local coordinate resolver."
        }
    }
}

struct ScheduleExecutionOutcome {
    let binding: ScheduledTaskBinding?
    let assistantFollowUpMessage: String?
    let createdTask: WeatherTaskCreationResult?
}

protocol ScheduledTaskPollingControlling: AnyObject {
    func start()
    func stop()
}

final class ScheduledTaskRegistry {
    private let store: any ChatStoreProtocol
    private(set) var activeBindingsByTaskID: [String: ScheduledTaskBinding] = [:]

    init(store: any ChatStoreProtocol) {
        self.store = store
        reloadFromStore()
    }

    var hasActiveTasks: Bool {
        !activeBindingsByTaskID.isEmpty
    }

    var activeTaskCount: Int {
        activeBindingsByTaskID.count
    }

    var activeBindings: [ScheduledTaskBinding] {
        Array(activeBindingsByTaskID.values)
    }

    func reloadFromStore() {
        do {
            let summaries = try store.loadChats()
            var updatedBindings: [String: ScheduledTaskBinding] = [:]
            for summary in summaries {
                let chat = try store.loadChat(id: summary.id)
                for binding in chat.scheduledTaskBindings {
                    updatedBindings[binding.taskID] = binding
                }
            }
            activeBindingsByTaskID = updatedBindings
        } catch {
            debugLog("registry reload failed: \(error.localizedDescription)")
            activeBindingsByTaskID = [:]
        }
    }

    private func debugLog(_ message: String) {
        print("🗂️ ScheduledTaskRegistry \(message)")
    }
}

final class ScheduledTaskPollingCoordinator: NSObject {
    private let pollingService: any ScheduledTaskPollingControlling
    private let registry: ScheduledTaskRegistry
    private let notificationCenter: NotificationCenter
    private var isAppActive: Bool = false
    private var isPollingRunning: Bool = false

    init(
        pollingService: any ScheduledTaskPollingControlling,
        registry: ScheduledTaskRegistry,
        notificationCenter: NotificationCenter = .default
    ) {
        self.pollingService = pollingService
        self.registry = registry
        self.notificationCenter = notificationCenter
        super.init()

        notificationCenter.addObserver(
            self,
            selector: #selector(handleScheduledTaskBindingsChanged),
            name: .scheduledTaskBindingsChanged,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(handleChatDeleted),
            name: .chatDeleted,
            object: nil
        )
    }

    deinit {
        notificationCenter.removeObserver(self)
    }

    var hasActiveScheduledTasks: Bool {
        registry.hasActiveTasks
    }

    var shouldRunPolling: Bool {
        isAppActive && registry.hasActiveTasks
    }

    func appDidBecomeActive() {
        isAppActive = true
        registry.reloadFromStore()
        reconcile(reason: "app became active")
    }

    func appDidBecomeInactive() {
        isAppActive = false
        reconcile(reason: "app moved to background")
    }

    func scheduledTasksDidChange() {
        registry.reloadFromStore()
        reconcile(reason: "scheduled tasks changed")
    }

    @objc
    private func handleScheduledTaskBindingsChanged() {
        scheduledTasksDidChange()
    }

    @objc
    private func handleChatDeleted() {
        registry.reloadFromStore()
        reconcile(reason: "chat deleted")
    }

    private func reconcile(reason: String) {
        if shouldRunPolling {
            guard !isPollingRunning else {
                debugLog("Polling unchanged: already running (\(reason), activeTasks=\(registry.activeTaskCount))")
                return
            }
            pollingService.start()
            isPollingRunning = true
            debugLog("Polling started: \(reason), app active and \(registry.activeTaskCount) active scheduled task(s) present")
            return
        }

        guard isPollingRunning else {
            let explanation = isAppActive
                ? "no active scheduled tasks"
                : "app inactive"
            debugLog("Polling not started: \(explanation) (\(reason))")
            return
        }

        pollingService.stop()
        isPollingRunning = false
        let stopReason = isAppActive
            ? "no active scheduled tasks remain"
            : "app moved to background"
        debugLog("Polling stopped: \(stopReason) (\(reason))")
    }

    private func debugLog(_ message: String) {
        print("🎛️ ScheduledTaskPollingCoordinator \(message)")
    }
}

protocol ScheduleActionExecuting {
    func execute(scheduleResponse: ScheduleLLMResponse, chatID: UUID) async -> Result<ScheduleExecutionOutcome, Error>
}

final class ScheduleActionExecutor: ScheduleActionExecuting {
    private let mcpService: any MCPServicing
    private let cityResolver: any CityCoordinateResolving
    private let endpointProvider: () -> String

    init(
        mcpService: any MCPServicing = MCPService(),
        cityResolver: any CityCoordinateResolving = CityCoordinateResolver(),
        endpointProvider: @escaping () -> String = { AppSettings.mcpServerURL() }
    ) {
        self.mcpService = mcpService
        self.cityResolver = cityResolver
        self.endpointProvider = endpointProvider
    }

    func execute(scheduleResponse: ScheduleLLMResponse, chatID: UUID) async -> Result<ScheduleExecutionOutcome, Error> {
        guard scheduleResponse.intent == .createSchedule, let schedule = scheduleResponse.schedule else {
            return .failure(ScheduleActionExecutorError.notCreateSchedule)
        }
        guard schedule.kind == .weather else {
            return .failure(ScheduleActionExecutorError.unsupportedKind(schedule.kind.rawValue))
        }
        guard let intervalMinutes = schedule.intervalMinutes else {
            return .failure(ScheduleActionExecutorError.missingInterval)
        }
        guard let city = cityName(from: schedule.parameters) else {
            return .failure(ScheduleActionExecutorError.missingCity)
        }
        guard let coordinates = cityResolver.resolveCity(city) else {
            return .failure(ScheduleActionExecutorError.cityNotFound(city))
        }

        do {
            let endpoint = endpointProvider()
            let result = try await mcpService.callTool(
                endpoint: endpoint,
                name: "create_weather_task",
                arguments: [
                    "title": .string(schedule.title),
                    "latitude": .number(coordinates.latitude),
                    "longitude": .number(coordinates.longitude),
                    "interval_minutes": .number(Double(intervalMinutes))
                ]
            )
            let createdTask = try result.decodedPayload(WeatherTaskCreationResult.self)
            let binding = ScheduledTaskBinding(
                taskID: createdTask.taskId,
                chatID: chatID,
                kind: .weather,
                title: schedule.title,
                createdAt: Date()
            )
            return .success(
                ScheduleExecutionOutcome(
                    binding: binding,
                    assistantFollowUpMessage: "Scheduled task created. taskId=\(createdTask.taskId)",
                    createdTask: createdTask
                )
            )
        } catch {
            return .failure(error)
        }
    }

    private func cityName(from parameters: [String: RawJSONValue]) -> String? {
        if let city = parameters["city"]?.stringValue, !city.isEmpty {
            return city
        }
        if let city = parameters["location"]?.stringValue, !city.isEmpty {
            return city
        }
        return nil
    }
}

final class ScheduledTaskPollingService: ScheduledTaskPollingControlling {
    private let store: any ChatStoreProtocol
    private let mcpService: any MCPServicing
    private let endpointProvider: () -> String
    private let notificationCenter: NotificationCenter
    private let pollIntervalNanoseconds: UInt64
    private var loopTask: Task<Void, Never>?

    init(
        store: any ChatStoreProtocol,
        mcpService: any MCPServicing = MCPService(),
        endpointProvider: @escaping () -> String = { AppSettings.mcpServerURL() },
        notificationCenter: NotificationCenter = .default,
        pollInterval: TimeInterval = 15
    ) {
        self.store = store
        self.mcpService = mcpService
        self.endpointProvider = endpointProvider
        self.notificationCenter = notificationCenter
        self.pollIntervalNanoseconds = UInt64(max(5, pollInterval) * 1_000_000_000)
    }

    func start() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            await self?.runLoop()
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
    }

    func pollOnce() async {
        await retryPendingAcks()
        do {
            let result = try await mcpService.callTool(
                endpoint: endpointProvider(),
                name: "list_ready_task_results",
                arguments: ["limit": .number(20)]
            )
            let readyResults = try decodeReadyResults(from: result)
            for readyResult in readyResults {
                await deliver(readyResult)
            }
        } catch {
            debugLog("poll failed: \(error.localizedDescription)")
        }
    }

    private func runLoop() async {
        while !Task.isCancelled {
            await pollOnce()
            try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }
    }

    private func deliver(_ readyResult: ReadyScheduledTaskResult) async {
        do {
            guard let chatID = try findChatID(for: readyResult.taskId) else {
                debugLog("ready result \(readyResult.resultId) has unknown taskId \(readyResult.taskId)")
                return
            }

            var chat = try store.loadChat(id: chatID)
            if chat.deliveredResultIDs.contains(readyResult.resultId) || chat.pendingAckResultIDs.contains(readyResult.resultId) {
                return
            }

            let message = Message(
                chatId: chat.id,
                role: .assistant,
                content: readyResult.summary
            )
            chat.appendMessageUsingCurrentStrategy(message, strategy: AppSettings.contextStrategyKind())
            chat.pendingAckResultIDs.append(readyResult.resultId)
            chat.updatedAt = Date()
            try store.save(chat: chat)
            postChatUpdated(chatID)

            do {
                try await ackResultIDs([readyResult.resultId], for: chat.id)
            } catch {
                debugLog("ack failed for \(readyResult.resultId): \(error.localizedDescription)")
            }
        } catch {
            debugLog("delivery failed for \(readyResult.resultId): \(error.localizedDescription)")
        }
    }

    private func retryPendingAcks() async {
        do {
            let chatSummaries = try store.loadChats()
            for summary in chatSummaries {
                let chat = try store.loadChat(id: summary.id)
                guard !chat.pendingAckResultIDs.isEmpty else { continue }
                do {
                    try await ackResultIDs(chat.pendingAckResultIDs, for: chat.id)
                } catch {
                    debugLog("retry ack failed for chat \(chat.id): \(error.localizedDescription)")
                }
            }
        } catch {
            debugLog("failed to load chats for pending ack retry: \(error.localizedDescription)")
        }
    }

    private func ackResultIDs(_ resultIDs: [String], for chatID: UUID) async throws {
        guard !resultIDs.isEmpty else { return }
        _ = try await mcpService.callTool(
            endpoint: endpointProvider(),
            name: "ack_task_results",
            arguments: [
                "result_ids": .array(resultIDs.map(RawJSONValue.string))
            ]
        )
        var chat = try store.loadChat(id: chatID)
        for resultID in resultIDs {
            if !chat.deliveredResultIDs.contains(resultID) {
                chat.deliveredResultIDs.append(resultID)
            }
        }
        chat.pendingAckResultIDs.removeAll { resultIDs.contains($0) }
        chat.updatedAt = Date()
        try store.save(chat: chat)
        postChatUpdated(chatID)
    }

    private func findChatID(for taskID: String) throws -> UUID? {
        let summaries = try store.loadChats()
        for summary in summaries {
            let chat = try store.loadChat(id: summary.id)
            if chat.scheduledTaskBindings.contains(where: { $0.taskID == taskID }) {
                return chat.id
            }
        }
        return nil
    }

    private func decodeReadyResults(from result: MCPToolCallResult) throws -> [ReadyScheduledTaskResult] {
        if let array = try? result.decodedPayload([ReadyScheduledTaskResult].self) {
            return array
        }
        if let envelope = try? result.decodedPayload(ReadyTaskResultsEnvelope.self) {
            return envelope.results ?? envelope.items ?? []
        }
        throw MCPToolDecodingError.missingPayload
    }

    private func postChatUpdated(_ chatID: UUID) {
        DispatchQueue.main.async {
            self.notificationCenter.post(name: .chatUpdated, object: chatID)
        }
    }

    private func debugLog(_ message: String) {
        print("⏱️ ScheduledTaskPolling \(message)")
    }
}

private struct ReadyTaskResultsEnvelope: Decodable {
    let results: [ReadyScheduledTaskResult]?
    let items: [ReadyScheduledTaskResult]?
}
