import SwiftUI

struct LongTermMemoryView: View {
    let store: any UserMemoryStoreProtocol

    @StateObject private var manager: UserProfileManager
    @State private var tab: Int = 0
    @State private var profileNameDraft: String = ""
    @State private var isRenameDialogShown: Bool = false
    @State private var isDeleteConfirmShown: Bool = false

    init(store: any UserMemoryStoreProtocol) {
        self.store = store
        _manager = StateObject(wrappedValue: UserProfileManager(store: store))
    }

    var body: some View {
        VStack {
            Picker("Memory", selection: $tab) {
                Text("Profile").tag(0)
                Text("Facts").tag(1)
                Text("Policies").tag(2)
            }
            .pickerStyle(.segmented)
            .padding()

            if tab == 0 {
                profileTab
            } else if tab == 1 {
                editableList(title: "Facts", items: factsBinding)
                .padding()
            } else {
                editableList(title: "Policies", items: policiesBinding)
                .padding()
            }
        }
        .navigationTitle("Memory")
        .onAppear {
            manager.load()
        }
        .alert("Error", isPresented: Binding(
            get: { manager.errorMessage != nil },
            set: { if !$0 { manager.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(manager.errorMessage ?? "")
        }
        .alert("Rename profile", isPresented: $isRenameDialogShown) {
            TextField("Profile name", text: $profileNameDraft)
            Button("Save") {
                manager.renameActiveProfile(profileNameDraft)
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete active profile?", isPresented: $isDeleteConfirmShown) {
            Button("Delete", role: .destructive) {
                manager.deleteActiveProfile()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var profileTab: some View {
        Form {
            Section("Active Profile") {
                Picker("Profile", selection: Binding(
                    get: { manager.activeProfileId },
                    set: { manager.setActive($0) }
                )) {
                    ForEach(manager.profiles) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                .pickerStyle(.menu)

                Menu("Manage") {
                    Button("New profile") {
                        manager.createProfile()
                    }
                    Button("Rename profile") {
                        profileNameDraft = manager.activeProfile.name
                        isRenameDialogShown = true
                    }
                    Button("Duplicate profile") {
                        manager.duplicateActiveProfile()
                    }
                    Button("Delete profile", role: .destructive) {
                        isDeleteConfirmShown = true
                    }
                }
            }

            Section("Profile") {
                labeledField(
                    title: "Name",
                    text: Binding(
                        get: { manager.activeProfile.name },
                        set: { value in manager.updateActive { $0.name = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Profile \(max(1, manager.profiles.count))" : value } }
                    ),
                    placeholder: "Default"
                )

                labeledField(
                    title: "Language",
                    text: Binding(
                        get: { manager.activeProfile.language },
                        set: { value in manager.updateActive { $0.language = value } }
                    ),
                    placeholder: "Russian / English"
                )

                labeledField(
                    title: "Tone",
                    text: Binding(
                        get: { manager.activeProfile.tone },
                        set: { value in manager.updateActive { $0.tone = value } }
                    ),
                    placeholder: "Concise, neutral"
                )

                labeledField(
                    title: "Verbosity",
                    text: Binding(
                        get: { manager.activeProfile.verbosity },
                        set: { value in manager.updateActive { $0.verbosity = value } }
                    ),
                    placeholder: "Short / Detailed"
                )

                VStack(alignment: .leading, spacing: 6) {
                    Text("Style")
                        .font(.subheadline.weight(.semibold))
                    TextEditor(text: Binding(
                        get: { manager.activeProfile.style },
                        set: { value in manager.updateActive { $0.style = value } }
                    ))
                    .frame(minHeight: 110)
                    .padding(8)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    private func labeledField(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.sentences)
        }
        .padding(.vertical, 2)
    }

    private func editableList(
        title: String,
        items: Binding<[String]>
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            List {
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
                                    var updated = items.wrappedValue
                                    updated[index] = newValue
                                    items.wrappedValue = updated
                                }
                            )
                        )
                        Spacer()
                        Button(role: .destructive) {
                            guard index < items.wrappedValue.count else { return }
                            var updated = items.wrappedValue
                            updated.remove(at: index)
                            items.wrappedValue = updated
                        } label: {
                            Image(systemName: "trash")
                        }
                    }
                }
                Button("Add item") {
                    var updated = items.wrappedValue
                    updated.append("")
                    items.wrappedValue = updated
                }
            }
        }
    }

    private var factsBinding: Binding<[String]> {
        Binding(
            get: { manager.memory.facts },
            set: { newValue in
                manager.setFacts(newValue)
            }
        )
    }

    private var policiesBinding: Binding<[String]> {
        Binding(
            get: { manager.memory.policies },
            set: { newValue in
                manager.setPolicies(newValue)
            }
        )
    }
}
