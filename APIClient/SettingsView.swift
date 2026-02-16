import SwiftUI

struct SettingsView: View {
    @State private var apiKey: String = ""
    @State private var savedKeyMasked: String? = nil
    @State private var saveSuccessMessage: String? = nil

    private let keychain: KeychainManaging = KeychainManager()

    var body: some View {
        Form {
            Section(header: Text("OpenAI API Key")) {
                if let masked = savedKeyMasked {
                    HStack {
                        Text("Saved key:")
                        Spacer()
                        Text(masked)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("No key saved yet.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                TextField("Enter API Key", text: $apiKey)
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }

            Section {
                Button("Save") {
                    saveKey()
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let message = saveSuccessMessage {
                    Text(message)
                        .foregroundStyle(.green)
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            loadExistingKey()
        }
    }

    private func loadExistingKey() {
        if let existing = keychain.readKey(), !existing.isEmpty {
            // Do not prefill the text field with the real key; show only a masked version.
            let maskCount = min(existing.count, 10)
            savedKeyMasked = String(repeating: "•", count: maskCount)
        } else {
            savedKeyMasked = nil
        }
    }

    private func saveKey() {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if keychain.save(key: trimmed) {
            apiKey = ""
            saveSuccessMessage = "API key saved successfully."
            loadExistingKey()
        } else {
            saveSuccessMessage = "Failed to save API key. Please try again."
        }
    }
}