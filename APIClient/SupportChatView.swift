import SwiftUI

struct SupportChatView: View {
    @StateObject private var viewModel: SupportChatViewModel
    @State private var selectedDebugInfo: SupportAnswerDebugInfo?

    @MainActor
    init() {
        _viewModel = StateObject(wrappedValue: SupportChatViewModel())
    }

    @MainActor
    init(viewModel: SupportChatViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    var body: some View {
        VStack(spacing: 12) {
            inputSection
            messagesSection

            if viewModel.isLoading {
                ProgressView("Preparing support answer...")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                Task {
                    await viewModel.send()
                }
            } label: {
                HStack {
                    Spacer()
                    Text("Ask Support Assistant")
                        .fontWeight(.semibold)
                    Spacer()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isLoading)
        }
        .padding()
        .navigationTitle("Support")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let selectedDebugInfo {
                    NavigationLink {
                        SupportDebugInspectorView(debugInfo: selectedDebugInfo)
                    } label: {
                        Text("Inspector")
                    }
                }
            }
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Support Request")
                .font(.headline)

            TextField("User ID", text: $viewModel.userId, prompt: Text("u1"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            TextField("Ticket ID", text: $viewModel.ticketId, prompt: Text("t1"))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            TextEditor(text: $viewModel.question)
                .frame(minHeight: 90, maxHeight: 140)
                .padding(8)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private var messagesSection: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if viewModel.messages.isEmpty {
                    Text("Enter a user ID, a ticket ID, and a question to run the support flow.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(viewModel.messages) { message in
                        messageBubble(message)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func messageBubble(_ message: SupportChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(message.role.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let debugInfo = message.debugInfo {
                    NavigationLink {
                        SupportDebugInspectorView(debugInfo: debugInfo)
                    } label: {
                        Text("Inspect")
                            .font(.caption)
                    }
                    .simultaneousGesture(TapGesture().onEnded {
                        selectedDebugInfo = debugInfo
                    })
                }
            }

            Text(message.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(bubbleColor(for: message.role))
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func bubbleColor(for role: SupportChatMessageRole) -> Color {
        switch role {
        case .user:
            return Color.accentColor.opacity(0.12)
        case .assistant:
            return Color(.secondarySystemBackground)
        }
    }
}

struct SupportDebugInspectorView: View {
    let debugInfo: SupportAnswerDebugInfo

    var body: some View {
        List {
            Section("Request") {
                metadataRow("User ID", value: debugInfo.request.trimmedUserId)
                metadataRow("Ticket ID", value: debugInfo.request.trimmedTicketId)
                Text(debugInfo.request.trimmedQuestion)
                    .textSelection(.enabled)
            }

            Section("Context Status") {
                metadataRow("User context", value: debugInfo.context.user == nil ? "Unavailable" : "Loaded")
                metadataRow("Ticket context", value: debugInfo.context.ticket == nil ? "Unavailable" : "Loaded")
                metadataRow("Ticket matches user", value: consistencyLabel(debugInfo.context.ticketMatchesUser))
                metadataRow("RAG chunks", value: "\(debugInfo.context.ragChunks.count)")
                if !debugInfo.context.warnings.isEmpty {
                    Text(debugInfo.context.warnings.joined(separator: "\n"))
                        .foregroundStyle(.secondary)
                }
            }

            if let user = debugInfo.context.user {
                Section("User Context") {
                    Text(user.prettyPrinted)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
            }

            if let ticket = debugInfo.context.ticket {
                Section("Ticket Context") {
                    Text(ticket.prettyPrinted)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                }
            }

            if !debugInfo.context.ragChunks.isEmpty {
                Section("RAG Chunks") {
                    ForEach(debugInfo.context.ragChunks) { chunk in
                        NavigationLink {
                            RAGResultDetailView(result: chunk)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(chunk.source)
                                Text(chunk.text.condensedSummary(limit: 120))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Section("Prompt") {
                Text(debugInfo.prompt.combinedPrompt)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }

            Section("Answer") {
                metadataRow("Model", value: debugInfo.llmModel)
                Text(debugInfo.answer)
                    .textSelection(.enabled)
            }

            Section("Trace") {
                NavigationLink {
                    ExecutionTraceDetailView(trace: debugInfo.trace)
                } label: {
                    Text("\(debugInfo.trace.steps.count) steps • \(debugInfo.trace.totalDurationMs) ms")
                }
            }
        }
        .navigationTitle("Support Inspector")
    }

    private func metadataRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value.isEmpty ? "—" : value)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func consistencyLabel(_ value: Bool?) -> String {
        guard let value else {
            return "Unknown"
        }

        return value ? "Yes" : "No"
    }
}
