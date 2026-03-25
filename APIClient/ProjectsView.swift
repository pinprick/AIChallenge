import SwiftUI

struct ProjectsView: View {
    let chatStore: any ChatStoreProtocol
    let projectStore: any ProjectStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging
    let userMemoryStore: any UserMemoryStoreProtocol

    @State private var projects: [Project] = []
    @State private var newProjectName: String = ""
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section("Create Project") {
                TextField("Project name", text: $newProjectName)
                Button("Create") {
                    createProject()
                }
                .disabled(newProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Section("Projects") {
                if projects.isEmpty {
                    Text("No projects yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(projects) { project in
                        NavigationLink {
                            ProjectDetailView(
                                projectId: project.id,
                                chatStore: chatStore,
                                projectStore: projectStore,
                                client: client,
                                keychain: keychain,
                                userMemoryStore: userMemoryStore
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(project.name)
                                Text(project.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete(perform: deleteProject)
                }
            }
        }
        .navigationTitle("Projects")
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
            projects = try projectStore.loadProjects()
        } catch {
            errorMessage = "Failed to load projects."
        }
    }

    private func createProject() {
        do {
            _ = try projectStore.createProject(name: newProjectName)
            newProjectName = ""
            load()
        } catch {
            errorMessage = "Failed to create project."
        }
    }

    private func deleteProject(at offsets: IndexSet) {
        guard let index = offsets.first else { return }
        do {
            try projectStore.deleteProject(id: projects[index].id)
            load()
        } catch {
            errorMessage = "Failed to delete project."
        }
    }
}

struct ProjectDetailView: View {
    let projectId: UUID
    let chatStore: any ChatStoreProtocol
    let projectStore: any ProjectStoreProtocol
    let client: any LLMClient
    let keychain: KeychainManaging
    let userMemoryStore: any UserMemoryStoreProtocol

    @State private var project: Project?
    @State private var chats: [ChatSummary] = []
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let project {
                Section("Project") {
                    TextField("Name", text: Binding(
                        get: { project.name },
                        set: { newValue in updateProject { $0.name = newValue } }
                    ))
                    TextField("Description", text: Binding(
                        get: { project.details },
                        set: { newValue in updateProject { $0.details = newValue } }
                    ), axis: .vertical)

                    Picker("Working memory mode", selection: Binding(
                        get: { project.defaultWorkingMemoryMode },
                        set: { value in updateProject { $0.defaultWorkingMemoryMode = value } }
                    )) {
                        ForEach(WorkingMemoryMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Picker("Long-term mode", selection: Binding(
                        get: { project.defaultLongTermMemoryMode },
                        set: { value in updateProject { $0.defaultLongTermMemoryMode = value } }
                    )) {
                        ForEach(LongTermMemoryMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                }

                Section {
                    NavigationLink("Working memory") {
                        WorkingMemoryEditorView(projectId: projectId, projectStore: projectStore)
                    }
                    NavigationLink("Invariants") {
                        ProjectInvariantsEditorView(projectId: projectId, projectStore: projectStore)
                    }
                }

                Section("Chats in Project") {
                    Button("New chat in this project") {
                        createChatInProject()
                    }

                    if chats.isEmpty {
                        Text("No chats yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(chats) { chat in
                            NavigationLink {
                                ChatDetailView(
                                    chatId: chat.id,
                                    store: chatStore,
                                    projectStore: projectStore,
                                    userMemoryStore: userMemoryStore,
                                    client: client,
                                    keychain: keychain,
                                    onChatChanged: load
                                )
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(chat.title)
                                    Text(chat.updatedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(project?.name ?? "Project")
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .chatUpdated)) { _ in
            load()
        }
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
            let allChats = try chatStore.loadChats()
            chats = allChats.filter { $0.projectId == projectId }
        } catch {
            errorMessage = "Failed to load project."
        }
    }

    private func updateProject(_ mutate: (inout Project) -> Void) {
        guard var current = project else { return }
        mutate(&current)
        current.updatedAt = Date()
        do {
            try projectStore.saveProject(current)
            project = current
        } catch {
            errorMessage = "Failed to update project."
        }
    }

    private func createChatInProject() {
        do {
            _ = try chatStore.createChat(systemInstructions: "", projectId: projectId)
            load()
        } catch {
            errorMessage = "Failed to create chat."
        }
    }
}

struct WorkingMemoryEditorView: View {
    let projectId: UUID
    let projectStore: any ProjectStoreProtocol

    @State private var project: Project?
    @State private var tab: Int = 0
    @State private var errorMessage: String?

    var body: some View {
        VStack {
            Picker("Mode", selection: $tab) {
                Text("Summary").tag(0)
                Text("Structured").tag(1)
            }
            .pickerStyle(.segmented)
            .padding([.horizontal, .top])

            if let project {
                if tab == 0 {
                    VStack(alignment: .leading, spacing: 8) {
                        TextEditor(text: Binding(
                            get: { project.workingMemory.summary },
                            set: { value in updateMemory { $0.summary = value } }
                        ))
                        .frame(minHeight: 240)
                        .padding(8)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                        Button("Compress summary") {
                            compressSummary()
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding()
                } else {
                    Form {
                        TextField("Goal", text: Binding(
                            get: { project.workingMemory.structured.goal },
                            set: { value in updateMemory { $0.structured.goal = value } }
                        ))
                        TextField("Status", text: Binding(
                            get: { project.workingMemory.structured.status },
                            set: { value in updateMemory { $0.structured.status = value } }
                        ))
                        editableList(title: "Constraints", items: bindingStructuredArray(\.constraints))
                        editableList(title: "Decisions", items: bindingStructuredArray(\.decisions))
                        editableList(title: "TODO", items: bindingStructuredArray(\.todo))
                        editableList(title: "Glossary", items: bindingStructuredArray(\.glossary))
                        editableList(title: "Artifacts", items: bindingStructuredArray(\.artifacts))
                    }
                }
            }
        }
        .navigationTitle("Working Memory")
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

    private func editableList(
        title: String,
        items: Binding<[String]>
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ForEach(Array(items.wrappedValue.enumerated()), id: \.offset) { index, _ in
                HStack {
                    TextField(
                        "Enter \(title.lowercased()) item",
                        text: Binding(
                            get: {
                                guard index < items.wrappedValue.count else { return "" }
                                return items.wrappedValue[index]
                            },
                            set: { newValue in
                                guard index < items.wrappedValue.count else { return }
                                items.wrappedValue[index] = newValue
                            }
                        )
                    )
                    Spacer()
                    Button(role: .destructive) {
                        guard index < items.wrappedValue.count else { return }
                        items.wrappedValue.remove(at: index)
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }

            Button("Add") {
                items.wrappedValue.append("")
            }
        }
        .padding(.vertical, 4)
    }

    private func bindingStructuredArray(_ keyPath: WritableKeyPath<WorkingMemoryStructured, [String]>) -> Binding<[String]> {
        Binding(
            get: {
                project?.workingMemory.structured[keyPath: keyPath] ?? []
            },
            set: { updated in
                updateMemory { memory in
                    memory.structured[keyPath: keyPath] = updated
                }
            }
        )
    }

    private func load() {
        do {
            project = try projectStore.loadProject(id: projectId)
        } catch {
            errorMessage = "Failed to load working memory."
        }
    }

    private func updateMemory(_ mutate: (inout WorkingMemory) -> Void) {
        guard var current = project else { return }
        mutate(&current.workingMemory)
        current.workingMemory.updatedAt = Date()
        current.updatedAt = Date()
        do {
            try projectStore.saveProject(current)
            project = current
        } catch {
            errorMessage = "Failed to save working memory."
        }
    }

    private func compressSummary() {
        guard var current = project else { return }
        let lines = current.workingMemory.summary.components(separatedBy: .newlines)
        if lines.count > 20 {
            current.workingMemory.summary = lines.prefix(20).joined(separator: "\n")
        }
        current.workingMemory.updatedAt = Date()
        current.updatedAt = Date()
        do {
            try projectStore.saveProject(current)
            project = current
        } catch {
            errorMessage = "Failed to compress summary."
        }
    }
}
