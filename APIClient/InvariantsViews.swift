import SwiftUI

struct ProjectInvariantsEditorView: View {
    let projectId: UUID
    let projectStore: any ProjectStoreProtocol

    @State private var project: Project?
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let project {
                Section("Invariants") {
                    if project.invariants.isEmpty {
                        Text("No invariants configured.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(project.invariants.enumerated()), id: \.offset) { index, invariant in
                            HStack {
                                Text(invariant.description)
                                    .font(.subheadline)
                                Spacer()
                                Button(role: .destructive) {
                                    remove(at: index)
                                } label: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                }

                Section("Add") {
                    Button("MaxDeps (max=2)") {
                        add(.maxDeps(MaxDepsInvariant(max: 2)))
                    }
                    Button("NoBannedWords (hack, bypass)") {
                        add(.noBannedWords(NoBannedWordsInvariant(banned: ["hack", "bypass"])))
                    }
                    Button("StackOnly (swift, swiftui, ios)") {
                        add(.stackOnly(StackOnlyInvariant(allowed: ["swift", "swiftui", "ios"])))
                    }
                }
            }
        }
        .navigationTitle("Project Invariants")
        .onAppear(perform: load)
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func load() {
        do {
            project = try projectStore.loadProject(id: projectId)
        } catch {
            errorMessage = "Failed to load project invariants."
        }
    }

    private func add(_ invariant: AnyInvariant) {
        guard var project else { return }
        project.invariants.append(invariant)
        project.updatedAt = Date()
        do {
            try projectStore.saveProject(project)
            self.project = project
        } catch {
            errorMessage = "Failed to save project invariants."
        }
    }

    private func remove(at index: Int) {
        guard var project else { return }
        guard index >= 0, index < project.invariants.count else { return }
        project.invariants.remove(at: index)
        project.updatedAt = Date()
        do {
            try projectStore.saveProject(project)
            self.project = project
        } catch {
            errorMessage = "Failed to remove invariant."
        }
    }
}

struct ChatInvariantsOverrideView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol
    let projectStore: any ProjectStoreProtocol

    @State private var chat: Chat?
    @State private var useOverride: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let chat {
                Section("Scope") {
                    Toggle("Use chat override", isOn: Binding(
                        get: { useOverride },
                        set: { setOverrideEnabled($0) }
                    ))
                    let source = useOverride ? "Chat override" : "Project defaults"
                    Text("Active source: \(source)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Invariants") {
                    let invariants = currentInvariants(chat: chat)
                    if invariants.isEmpty {
                        Text("No invariants.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(invariants.enumerated()), id: \.offset) { index, invariant in
                            HStack {
                                Text(invariant.description)
                                Spacer()
                                if useOverride {
                                    Button(role: .destructive) {
                                        removeOverrideInvariant(at: index)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                }
                            }
                        }
                    }
                }

                if useOverride {
                    Section("Add to override") {
                        Button("MaxDeps (max=2)") {
                            addOverride(.maxDeps(MaxDepsInvariant(max: 2)))
                        }
                        Button("NoBannedWords (hack, bypass)") {
                            addOverride(.noBannedWords(NoBannedWordsInvariant(banned: ["hack", "bypass"])))
                        }
                        Button("StackOnly (swift, swiftui, ios)") {
                            addOverride(.stackOnly(StackOnlyInvariant(allowed: ["swift", "swiftui", "ios"])))
                        }
                    }
                }
            }
        }
        .navigationTitle("Chat Invariants")
        .onAppear(perform: load)
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func load() {
        do {
            let loaded = try store.loadChat(id: chatId)
            chat = loaded
            useOverride = loaded.invariantsOverride != nil
        } catch {
            errorMessage = "Failed to load chat invariants."
        }
    }

    private func currentInvariants(chat: Chat) -> [AnyInvariant] {
        if let override = chat.invariantsOverride {
            return override
        }
        guard let projectId = chat.projectId,
              let project = try? projectStore.loadProject(id: projectId) else {
            return []
        }
        return project.invariants
    }

    private func setOverrideEnabled(_ enabled: Bool) {
        guard var chat else { return }
        useOverride = enabled
        if enabled {
            let base = currentInvariants(chat: chat)
            chat.invariantsOverride = base
        } else {
            chat.invariantsOverride = nil
        }
        persist(chat)
    }

    private func addOverride(_ invariant: AnyInvariant) {
        guard var chat else { return }
        var values = chat.invariantsOverride ?? []
        values.append(invariant)
        chat.invariantsOverride = values
        persist(chat)
    }

    private func removeOverrideInvariant(at index: Int) {
        guard var chat else { return }
        guard var values = chat.invariantsOverride else { return }
        guard index >= 0, index < values.count else { return }
        values.remove(at: index)
        chat.invariantsOverride = values
        persist(chat)
    }

    private func persist(_ updated: Chat) {
        var chatToSave = updated
        chatToSave.updatedAt = Date()
        do {
            try store.save(chat: chatToSave)
            chat = chatToSave
        } catch {
            errorMessage = "Failed to save chat invariants."
        }
    }
}

struct TaskArtifactsView: View {
    let chatId: UUID
    let store: any ChatStoreProtocol

    @State private var chat: Chat?
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let task = chat?.taskContext {
                Section("Task State") {
                    Text("Stage: \(task.stage.rawValue)")
                    Text("Step: \(task.stepIndex)/\(task.stepTotal)")
                    Text("Expected action: \(task.expectedAction)")
                    Text("Paused: \(task.isPaused.description)")
                }
            }

            section(title: "Plan Artifact", value: pretty(chat?.planArtifact))
            section(title: "Execution Artifact", value: pretty(chat?.executionArtifact))
            section(title: "Validation Artifact", value: pretty(chat?.validationArtifact))

            if let violations = chat?.invariantViolations, !violations.isEmpty {
                Section("Invariant Violations") {
                    ForEach(violations) { violation in
                        Text(violation.description)
                    }
                }
            }
        }
        .navigationTitle("Task Artifacts")
        .onAppear(perform: load)
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func section(title: String, value: String) -> some View {
        Section(title) {
            Text(value)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
        }
    }

    private func load() {
        do {
            chat = try store.loadChat(id: chatId)
        } catch {
            errorMessage = "Failed to load artifacts."
        }
    }

    private func pretty<T: Encodable>(_ value: T?) -> String {
        guard let value else { return "—" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(AnyEncodable(value)),
              let text = String(data: data, encoding: .utf8) else {
            return "<failed to render>"
        }
        return text
    }
}

private struct AnyEncodable: Encodable {
    private let encodeFunc: (Encoder) throws -> Void

    init<T: Encodable>(_ value: T) {
        encodeFunc = value.encode(to:)
    }

    func encode(to encoder: Encoder) throws {
        try encodeFunc(encoder)
    }
}
