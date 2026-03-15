import Combine
import Foundation

enum MCPServerTransportType: String, Codable, CaseIterable, Identifiable {
    case sse
    case streamableHTTP
    case stdioBridge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sse:
            return "SSE"
        case .streamableHTTP:
            return "Streamable HTTP"
        case .stdioBridge:
            return "Stdio Bridge"
        }
    }
}

struct MCPServerConfig: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    var endpoint: String
    var transportType: MCPServerTransportType
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        name: String,
        endpoint: String,
        transportType: MCPServerTransportType = .streamableHTTP,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.endpoint = endpoint
        self.transportType = transportType
        self.isEnabled = isEnabled
    }

    static func legacyDefault(endpoint: String) -> MCPServerConfig {
        MCPServerConfig(
            name: "Default MCP",
            endpoint: endpoint,
            transportType: .streamableHTTP,
            isEnabled: true
        )
    }

    static func blank(index: Int) -> MCPServerConfig {
        MCPServerConfig(
            name: "MCP Server \(index)",
            endpoint: "http://127.0.0.1:8000/mcp",
            transportType: .streamableHTTP,
            isEnabled: true
        )
    }
}

enum MCPConnectionPhase: String, Codable {
    case disconnected
    case connecting
    case connected
    case failed
    case disabled
}

struct MCPConnectionState: Codable, Equatable {
    var phase: MCPConnectionPhase
    var detail: String?

    static let disconnected = MCPConnectionState(phase: .disconnected, detail: nil)
    static let connecting = MCPConnectionState(phase: .connecting, detail: nil)
    static let connected = MCPConnectionState(phase: .connected, detail: nil)
    static let disabled = MCPConnectionState(phase: .disabled, detail: nil)

    static func failed(_ detail: String) -> MCPConnectionState {
        MCPConnectionState(phase: .failed, detail: detail)
    }

    var label: String {
        switch phase {
        case .connected:
            return "Connected"
        case .connecting:
            return "Connecting"
        case .disconnected:
            return "Disconnected"
        case .disabled:
            return "Disabled"
        case .failed:
            return detail.map { "Failed: \($0)" } ?? "Failed"
        }
    }
}

struct MCPServerDebugSnapshot: Identifiable, Equatable {
    let id: UUID
    let config: MCPServerConfig
    let connectionState: MCPConnectionState
    let toolCount: Int
    let sessionID: String?
    let lastError: String?

    init(
        config: MCPServerConfig,
        connectionState: MCPConnectionState,
        toolCount: Int,
        sessionID: String?,
        lastError: String?
    ) {
        self.id = config.id
        self.config = config
        self.connectionState = connectionState
        self.toolCount = toolCount
        self.sessionID = sessionID
        self.lastError = lastError
    }
}

struct MCPToolRegistry {
    struct ToolGroup: Identifiable {
        let id: UUID
        let serverID: UUID
        let serverName: String
        let tools: [MCPToolDescriptor]
    }

    static let empty = MCPToolRegistry(tools: [])

    let tools: [MCPToolDescriptor]
    private let byID: [String: MCPToolDescriptor]
    private let byName: [String: MCPToolDescriptor]

    init(tools: [MCPToolDescriptor]) {
        let sorted = tools.sorted {
            if $0.resolvedServerName == $1.resolvedServerName {
                return $0.name < $1.name
            }
            return $0.resolvedServerName < $1.resolvedServerName
        }
        self.tools = sorted
        self.byID = Dictionary(uniqueKeysWithValues: sorted.map { ($0.resolvedID, $0) })
        self.byName = Dictionary(uniqueKeysWithValues: sorted.map { ($0.name, $0) })
    }

    static func build(serverTools: [(config: MCPServerConfig, tools: [MCPToolDescriptor])]) -> MCPToolRegistry {
        let safeNameCounts = Dictionary(grouping: serverTools.flatMap { entry in
            entry.tools.map { sanitizeToolName($0.name) }
        }, by: { $0 }).mapValues(\.count)

        let registered = serverTools.flatMap { entry -> [MCPToolDescriptor] in
            let safeServerName = sanitizeToolName(entry.config.name)

            return entry.tools.map { tool in
                let rawSafeName = sanitizeToolName(tool.name)
                let isUniqueAcrossServers = (safeNameCounts[rawSafeName] ?? 0) == 1
                let publicName = isUniqueAcrossServers
                    ? rawSafeName
                    : sanitizeToolName("\(safeServerName)__\(tool.name)")

                return MCPToolDescriptor(
                    id: "\(entry.config.id.uuidString)::\(tool.name)",
                    serverID: entry.config.id,
                    serverName: entry.config.name,
                    name: publicName,
                    originalName: tool.name,
                    description: tool.description,
                    inputSchema: tool.inputSchema
                )
            }
        }

        return MCPToolRegistry(tools: registered)
    }

    func resolve(id: String) -> MCPToolDescriptor? {
        byID[id]
    }

    func resolve(publicName: String) -> MCPToolDescriptor? {
        byName[publicName]
    }

    func groupedByServer() -> [ToolGroup] {
        let grouped = Dictionary(grouping: tools) { descriptor in
            descriptor.serverID ?? UUID()
        }

        return grouped.keys.sorted { lhs, rhs in
            let leftName = grouped[lhs]?.first?.resolvedServerName ?? ""
            let rightName = grouped[rhs]?.first?.resolvedServerName ?? ""
            return leftName < rightName
        }.map { key in
            let tools = grouped[key] ?? []
            return ToolGroup(
                id: key,
                serverID: key,
                serverName: tools.first?.resolvedServerName ?? "Unknown Server",
                tools: tools
            )
        }
    }

    private static func sanitizeToolName(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-" {
                return Character(scalar)
            }
            return "_"
        }

        var sanitized = String(scalars)
            .replacingOccurrences(of: "__", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))

        if sanitized.isEmpty {
            sanitized = "tool"
        }

        if let first = sanitized.first, first.isNumber {
            sanitized = "tool_\(sanitized)"
        }

        if sanitized.count > 64 {
            let index = sanitized.index(sanitized.startIndex, offsetBy: 64)
            sanitized = String(sanitized[..<index])
        }

        return sanitized
    }
}

struct MCPOrchestratorSnapshot {
    let servers: [MCPServerDebugSnapshot]
    let registry: MCPToolRegistry
    let refreshedAt: Date

    static let empty = MCPOrchestratorSnapshot(
        servers: [],
        registry: .empty,
        refreshedAt: .distantPast
    )

    var enabledServerCount: Int {
        servers.filter(\.config.isEnabled).count
    }

    var connectedServerCount: Int {
        servers.filter { $0.connectionState.phase == .connected }.count
    }
}

struct MCPToolExecutionResult {
    let descriptor: MCPToolDescriptor
    let result: MCPToolCallResult
    let durationMs: Int
    let serverName: String
}

enum MCPOrchestratorError: LocalizedError {
    case unsupportedTransport(MCPServerTransportType)
    case toolNotFound(String)
    case sessionUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedTransport(let transportType):
            return "\(transportType.title) transport is not implemented in this build."
        case .toolNotFound(let name):
            return "Tool '\(name)' was not found in the unified MCP registry."
        case .sessionUnavailable(let serverName):
            return "MCP session for \(serverName) is unavailable."
        }
    }
}

protocol MCPOrchestrating: Sendable {
    func refreshFromSettings() async -> MCPOrchestratorSnapshot
    func snapshot() async -> MCPOrchestratorSnapshot
    func availableTools() async -> [MCPToolDescriptor]
    func executeTool(namedPublicName: String, arguments: [String: RawJSONValue]) async throws -> MCPToolExecutionResult
}

actor MCPServerSession {
    private var config: MCPServerConfig
    private var connectionState: MCPConnectionState
    private var cachedTools: [MCPToolDescriptor]
    private var sessionID: String?
    private var lastError: String?
    private let service: any MCPServicing

    init(config: MCPServerConfig, service: any MCPServicing = MCPService()) {
        self.config = config
        self.connectionState = config.isEnabled ? .disconnected : .disabled
        self.cachedTools = []
        self.sessionID = nil
        self.lastError = nil
        self.service = service
    }

    func apply(config: MCPServerConfig) {
        self.config = config
        if !config.isEnabled {
            connectionState = .disabled
            cachedTools = []
            sessionID = nil
        } else if connectionState.phase == .disabled {
            connectionState = .disconnected
        }
    }

    func connect() async throws {
        guard config.isEnabled else {
            connectionState = .disabled
            return
        }

        switch config.transportType {
        case .sse, .streamableHTTP:
            break
        case .stdioBridge:
            connectionState = .failed(MCPOrchestratorError.unsupportedTransport(config.transportType).localizedDescription)
            throw MCPOrchestratorError.unsupportedTransport(config.transportType)
        }

        connectionState = .connecting
        do {
            let result = try await service.connectAndLoadTools(endpoint: config.endpoint)
            sessionID = result.sessionID
            cachedTools = result.tools
            lastError = nil
            connectionState = .connected
        } catch {
            cachedTools = []
            lastError = error.localizedDescription
            connectionState = .failed(error.localizedDescription)
            throw error
        }
    }

    func disconnect() async {
        cachedTools = []
        sessionID = nil
        lastError = nil
        connectionState = config.isEnabled ? .disconnected : .disabled
    }

    func listTools() async throws -> [MCPToolDescriptor] {
        if connectionState.phase != .connected || cachedTools.isEmpty {
            try await connect()
        }
        return cachedTools
    }

    func callTool(name: String, arguments: [String: RawJSONValue]) async throws -> MCPToolCallResult {
        if connectionState.phase != .connected {
            try await connect()
        }

        do {
            let result = try await service.callTool(
                endpoint: config.endpoint,
                name: name,
                arguments: arguments
            )
            lastError = nil
            connectionState = .connected
            return result
        } catch {
            lastError = error.localizedDescription
            connectionState = .failed(error.localizedDescription)
            throw error
        }
    }

    func snapshot() -> MCPServerDebugSnapshot {
        MCPServerDebugSnapshot(
            config: config,
            connectionState: connectionState,
            toolCount: cachedTools.count,
            sessionID: sessionID,
            lastError: lastError
        )
    }
}

actor MCPOrchestrator: MCPOrchestrating {
    static let shared = MCPOrchestrator()

    private var sessions: [UUID: MCPServerSession] = [:]
    private var registry: MCPToolRegistry = .empty
    private var serverSnapshots: [UUID: MCPServerDebugSnapshot] = [:]
    private var refreshedAt: Date = .distantPast

    func refreshFromSettings() async -> MCPOrchestratorSnapshot {
        await refresh(with: AppSettings.mcpServerConfigs())
    }

    func snapshot() async -> MCPOrchestratorSnapshot {
        MCPOrchestratorSnapshot(
            servers: serverSnapshots.values.sorted { $0.config.name < $1.config.name },
            registry: registry,
            refreshedAt: refreshedAt
        )
    }

    func availableTools() async -> [MCPToolDescriptor] {
        if registry.tools.isEmpty {
            _ = await refreshFromSettings()
        }
        return registry.tools
    }

    func executeTool(namedPublicName: String, arguments: [String: RawJSONValue]) async throws -> MCPToolExecutionResult {
        if registry.tools.isEmpty {
            _ = await refreshFromSettings()
        }

        guard let descriptor = registry.resolve(publicName: namedPublicName) else {
            throw MCPOrchestratorError.toolNotFound(namedPublicName)
        }

        guard let serverID = descriptor.serverID,
              let session = sessions[serverID] else {
            throw MCPOrchestratorError.sessionUnavailable(descriptor.resolvedServerName)
        }

        let start = DispatchTime.now().uptimeNanoseconds
        print("🔀 MCP route tool=\(descriptor.name) server=\(descriptor.resolvedServerName)")
        let result = try await session.callTool(
            name: descriptor.resolvedOriginalName,
            arguments: arguments
        )
        let end = DispatchTime.now().uptimeNanoseconds
        let durationMs = Int((end - start) / 1_000_000)
        print("🔀 MCP result tool=\(descriptor.name) server=\(descriptor.resolvedServerName) duration_ms=\(durationMs)")

        let snapshot = await session.snapshot()
        serverSnapshots[serverID] = snapshot

        return MCPToolExecutionResult(
            descriptor: descriptor,
            result: result,
            durationMs: durationMs,
            serverName: descriptor.resolvedServerName
        )
    }

    private func refresh(with configs: [MCPServerConfig]) async -> MCPOrchestratorSnapshot {
        let validIDs = Set(configs.map(\.id))
        sessions = sessions.filter { validIDs.contains($0.key) }
        serverSnapshots = serverSnapshots.filter { validIDs.contains($0.key) }

        var connectedServerTools: [(config: MCPServerConfig, tools: [MCPToolDescriptor])] = []

        for config in configs {
            let session = sessions[config.id] ?? MCPServerSession(config: config)
            sessions[config.id] = session
            await session.apply(config: config)

            if !config.isEnabled {
                await session.disconnect()
                serverSnapshots[config.id] = await session.snapshot()
                continue
            }

            do {
                try await session.connect()
                let tools = try await session.listTools()
                connectedServerTools.append((config: config, tools: tools))
            } catch {
                print("🔀 MCP refresh failed server=\(config.name) error=\(error.localizedDescription)")
            }

            serverSnapshots[config.id] = await session.snapshot()
        }

        registry = MCPToolRegistry.build(serverTools: connectedServerTools)
        refreshedAt = Date()

        return MCPOrchestratorSnapshot(
            servers: configs.compactMap { serverSnapshots[$0.id] }.sorted { $0.config.name < $1.config.name },
            registry: registry,
            refreshedAt: refreshedAt
        )
    }
}

@MainActor
final class MCPOrchestratorViewModel: ObservableObject {
    static let shared = MCPOrchestratorViewModel()

    @Published var configs: [MCPServerConfig] = []
    @Published var snapshot: MCPOrchestratorSnapshot = .empty
    @Published var isRefreshing: Bool = false

    private let orchestrator: any MCPOrchestrating

    init(orchestrator: any MCPOrchestrating = MCPOrchestrator.shared) {
        self.orchestrator = orchestrator
        self.configs = AppSettings.mcpServerConfigs()
    }

    func load() {
        configs = AppSettings.mcpServerConfigs()
        Task {
            await refreshAll()
        }
    }

    func addServer() {
        configs.append(.blank(index: configs.count + 1))
        persist()
    }

    func removeServers(at offsets: IndexSet) {
        configs.remove(atOffsets: offsets)
        persist()
        Task {
            await refreshAll()
        }
    }

    func updateConfig(_ config: MCPServerConfig, refresh: Bool = false) {
        guard let index = configs.firstIndex(where: { $0.id == config.id }) else { return }
        configs[index] = config
        persist()
        if refresh {
            Task {
                await refreshAll()
            }
        }
    }

    func refreshAll() async {
        isRefreshing = true
        defer { isRefreshing = false }
        snapshot = await orchestrator.refreshFromSettings()
        configs = AppSettings.mcpServerConfigs()
    }

    private func persist() {
        AppSettings.setMCPServerConfigs(configs)
    }
}
