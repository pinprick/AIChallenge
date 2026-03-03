import SwiftUI

struct LongTermMemoryView: View {
    let store: any UserMemoryStoreProtocol

    @State private var memory: UserLongTermMemory = .init()
    @State private var tab: Int = 0
    @State private var errorMessage: String?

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
                Form {
                    TextField("Language", text: binding(\.language))
                    TextField("Tone", text: binding(\.tone))
                    TextField("Verbosity", text: binding(\.verbosity))
                    TextField("Style", text: binding(\.style))
                }
            } else if tab == 1 {
                editableList(title: "Facts", items: bindingArray(\.facts))
                .padding()
            } else {
                editableList(title: "Policies", items: bindingArray(\.policies))
                .padding()
            }
        }
        .navigationTitle("Memory")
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
                                    items.wrappedValue[index] = newValue
                                    save()
                                }
                            )
                        )
                        Spacer()
                        Button(role: .destructive) {
                            guard index < items.wrappedValue.count else { return }
                            items.wrappedValue.remove(at: index)
                            save()
                        } label: {
                            Image(systemName: "trash")
                        }
                    }
                }
                Button("Add item") {
                    items.wrappedValue.append("")
                    save()
                }
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<UserLongTermMemory, String>) -> Binding<String> {
        Binding(
            get: { memory[keyPath: keyPath] },
            set: { value in
                memory[keyPath: keyPath] = value
                save()
            }
        )
    }

    private func bindingArray(_ keyPath: WritableKeyPath<UserLongTermMemory, [String]>) -> Binding<[String]> {
        Binding(
            get: { memory[keyPath: keyPath] },
            set: { newValue in
                memory[keyPath: keyPath] = newValue
                save()
            }
        )
    }

    private func load() {
        do {
            memory = try store.load()
        } catch {
            errorMessage = "Failed to load long-term memory."
        }
    }

    private func save() {
        do {
            memory.updatedAt = Date()
            try store.save(memory)
        } catch {
            errorMessage = "Failed to save long-term memory."
        }
    }
}
