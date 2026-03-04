import Foundation

@MainActor
final class UserProfileManager: ObservableObject {
    @Published private(set) var memory: UserLongTermMemory = .init()
    @Published var errorMessage: String?

    private let store: any UserMemoryStoreProtocol

    init(store: any UserMemoryStoreProtocol) {
        self.store = store
    }

    var profiles: [UserProfile] {
        memory.profiles
    }

    var activeProfileId: UUID {
        memory.activeProfileId
    }

    var activeProfile: UserProfile {
        memory.activeProfile
    }

    func load() {
        do {
            var loaded = try store.load()
            loaded.ensureValidActiveProfile()
            memory = loaded
            try store.save(loaded)
        } catch {
            errorMessage = "Failed to load profiles."
        }
    }

    func setActive(_ id: UUID) {
        memory.activeProfileId = id
        memory.ensureValidActiveProfile()
        save()
    }

    func updateActive(_ mutate: (inout UserProfile) -> Void) {
        memory.updateActiveProfile(mutate)
        save()
    }

    func createProfile() {
        let nextIndex = memory.profiles.count + 1
        let profile = UserProfile(name: "Profile \(nextIndex)")
        memory.profiles.append(profile)
        memory.activeProfileId = profile.id
        memory.updatedAt = Date()
        save()
    }

    func duplicateActiveProfile() {
        let source = memory.activeProfile
        let copy = UserProfile(
            name: "\(source.name) Copy",
            language: source.language,
            tone: source.tone,
            verbosity: source.verbosity,
            style: source.style
        )
        memory.profiles.append(copy)
        memory.activeProfileId = copy.id
        memory.updatedAt = Date()
        save()
    }

    func renameActiveProfile(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = "Profile \(max(1, memory.profiles.count))"
        updateActive { profile in
            profile.name = trimmed.isEmpty ? fallback : trimmed
        }
    }

    func deleteActiveProfile() {
        guard memory.profiles.count > 1 else {
            errorMessage = "Cannot delete the last profile."
            return
        }
        memory.profiles.removeAll { $0.id == memory.activeProfileId }
        memory.ensureValidActiveProfile()
        memory.updatedAt = Date()
        save()
    }

    func setFacts(_ facts: [String]) {
        memory.facts = facts
        memory.updatedAt = Date()
        save()
    }

    func setPolicies(_ policies: [String]) {
        memory.policies = policies
        memory.updatedAt = Date()
        save()
    }

    private func save() {
        do {
            memory.ensureValidActiveProfile()
            memory.updatedAt = Date()
            try store.save(memory)
        } catch {
            errorMessage = "Failed to save profiles."
        }
    }
}
