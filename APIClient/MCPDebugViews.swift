import SwiftUI

struct MCPServersView: View {
    @ObservedObject var viewModel: MCPOrchestratorViewModel

    var body: some View {
        List {
            Section {
                Button(viewModel.isRefreshing ? "Refreshing..." : "Refresh Connections") {
                    Task {
                        await viewModel.refreshAll()
                    }
                }
                .disabled(viewModel.isRefreshing)

                Button("Add Server") {
                    viewModel.addServer()
                }
            }

            Section("Configured Servers") {
                if viewModel.configs.isEmpty {
                    Text("No MCP servers configured yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.configs) { config in
                        serverSection(for: config)
                    }
                    .onDelete(perform: viewModel.removeServers)
                }
            }
        }
        .navigationTitle("MCP Servers")
        .onAppear {
            viewModel.load()
        }
    }

    @ViewBuilder
    private func serverSection(for config: MCPServerConfig) -> some View {
        let snapshot = viewModel.snapshot.servers.first(where: { $0.id == config.id })

        VStack(alignment: .leading, spacing: 10) {
            Toggle(
                "Enabled",
                isOn: Binding(
                    get: { config.isEnabled },
                    set: { newValue in
                        var updated = config
                        updated.isEnabled = newValue
                        viewModel.updateConfig(updated)
                    }
                )
            )

            TextField(
                "Server name",
                text: Binding(
                    get: { config.name },
                    set: { newValue in
                        var updated = config
                        updated.name = newValue
                        viewModel.updateConfig(updated)
                    }
                )
            )

            TextField(
                "Endpoint",
                text: Binding(
                    get: { config.endpoint },
                    set: { newValue in
                        var updated = config
                        updated.endpoint = newValue
                        viewModel.updateConfig(updated)
                    }
                )
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()

            Picker(
                "Transport",
                selection: Binding(
                    get: { config.transportType },
                    set: { newValue in
                        var updated = config
                        updated.transportType = newValue
                        viewModel.updateConfig(updated)
                    }
                )
            ) {
                ForEach(MCPServerTransportType.allCases) { transport in
                    Text(transport.title).tag(transport)
                }
            }
            .pickerStyle(.menu)

            HStack {
                Text("Connection")
                Spacer()
                Text(snapshot?.connectionState.label ?? "Idle")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Text("Tools")
                Spacer()
                Text("\(snapshot?.toolCount ?? 0)")
                    .foregroundStyle(.secondary)
            }

            if let sessionID = snapshot?.sessionID, !sessionID.isEmpty {
                HStack {
                    Text("Session")
                    Spacer()
                    Text(sessionID)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

struct MCPToolRegistryView: View {
    @ObservedObject var viewModel: MCPOrchestratorViewModel

    var body: some View {
        List {
            Section {
                Button(viewModel.isRefreshing ? "Refreshing..." : "Refresh Registry") {
                    Task {
                        await viewModel.refreshAll()
                    }
                }
                .disabled(viewModel.isRefreshing)
            }

            if viewModel.snapshot.registry.tools.isEmpty {
                Section {
                    Text("No tools discovered yet.")
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(viewModel.snapshot.registry.groupedByServer()) { group in
                    Section(group.serverName) {
                        ForEach(group.tools, id: \.resolvedID) { tool in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(tool.name)
                                    .font(.headline)

                                if tool.name != tool.resolvedOriginalName {
                                    Text("Remote name: \(tool.resolvedOriginalName)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }

                                if let description = tool.description, !description.isEmpty {
                                    Text(description)
                                        .font(.footnote)
                                }

                                if let schema = tool.inputSchema?.condensedSummary(limit: 180), !schema.isEmpty {
                                    Text(schema)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .navigationTitle("Tool Registry")
        .onAppear {
            viewModel.load()
        }
    }
}

struct ExecutionTraceListView: View {
    let traces: [AgentRunTrace]

    var body: some View {
        List {
            if traces.isEmpty {
                Text("No execution traces yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(traces.reversed())) { trace in
                    NavigationLink {
                        ExecutionTraceDetailView(trace: trace)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(trace.userText.condensedSummary(limit: 80))
                                .font(.body)
                            Text("\(trace.steps.count) steps • \(trace.totalDurationMs) ms • \(trace.status.rawValue)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Execution Trace")
    }
}

struct ExecutionTraceDetailView: View {
    let trace: AgentRunTrace

    var body: some View {
        List {
            Section("Run") {
                Text(trace.userText)
                Text("Status: \(trace.status.rawValue)")
                    .foregroundStyle(.secondary)
                Text("Duration: \(trace.totalDurationMs) ms")
                    .foregroundStyle(.secondary)
            }

            Section("Steps") {
                ForEach(trace.steps) { step in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Step \(step.stepIndex) • \(title(for: step))")
                            .font(.headline)
                        if let toolName = step.toolName {
                            Text("Tool: \(toolName)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        if let serverName = step.routedServerName {
                            Text("Server: \(serverName)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        if let argumentsSummary = step.argumentsSummary, !argumentsSummary.isEmpty {
                            Text("Args: \(argumentsSummary)")
                                .font(.footnote)
                        }
                        if let resultSummary = step.resultSummary, !resultSummary.isEmpty {
                            Text("Result: \(resultSummary)")
                                .font(.footnote)
                        }
                        if let detail = step.detail, !detail.isEmpty {
                            Text(detail)
                                .font(.footnote)
                                .foregroundStyle(step.status == .failure ? .red : .secondary)
                        }
                        Text("Duration: \(step.durationMs) ms • \(step.status.rawValue)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }

            if let finalAnswer = trace.finalAnswer, !finalAnswer.isEmpty {
                Section("Final Answer") {
                    Text(finalAnswer)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Trace Detail")
    }

    private func title(for step: AgentExecutionTraceStep) -> String {
        switch step.actionType {
        case .toolCall:
            return "Tool Call"
        case .finalAnswer:
            return "Final Answer"
        case .error:
            return "Error"
        }
    }
}
