import Foundation

protocol ProjectStoreProtocol {
    func createProject(name: String) throws -> Project
    func loadProjects() throws -> [Project]
    func loadProject(id: UUID) throws -> Project
    func saveProject(_ project: Project) throws
    func deleteProject(id: UUID) throws
}

protocol UserMemoryStoreProtocol {
    func load() throws -> UserLongTermMemory
    func save(_ memory: UserLongTermMemory) throws
}

final class LocalProjectStore: ProjectStoreProtocol {
    static let shared = LocalProjectStore()

    private let fileManager: FileManager
    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let base = appSupport.appendingPathComponent("APIClient", isDirectory: true)
        self.fileURL = base.appendingPathComponent("projects.json")
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder.dateDecodingStrategy = .iso8601
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func createProject(name: String) throws -> Project {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let project = Project(name: trimmed.isEmpty ? "New Project" : trimmed)
        var projects = try loadProjects()
        projects.insert(project, at: 0)
        try saveProjects(projects)
        return project
    }

    func loadProjects() throws -> [Project] {
        guard fileManager.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        return try decoder.decode([Project].self, from: data)
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func loadProject(id: UUID) throws -> Project {
        let projects = try loadProjects()
        guard let project = projects.first(where: { $0.id == id }) else {
            throw OpenAIClientError.requestFailed
        }
        return project
    }

    func saveProject(_ project: Project) throws {
        var projects = try loadProjects()
        if let index = projects.firstIndex(where: { $0.id == project.id }) {
            projects[index] = project
        } else {
            projects.append(project)
        }
        try saveProjects(projects)
    }

    func deleteProject(id: UUID) throws {
        var projects = try loadProjects()
        projects.removeAll { $0.id == id }
        try saveProjects(projects)
    }

    private func saveProjects(_ projects: [Project]) throws {
        let sorted = projects.sorted { $0.updatedAt > $1.updatedAt }
        let data = try encoder.encode(sorted)
        try atomicWrite(data: data, to: fileURL)
    }

    private func atomicWrite(data: Data, to destinationURL: URL) throws {
        let tempURL = destinationURL.appendingPathExtension("tmp")
        if fileManager.fileExists(atPath: tempURL.path) {
            try fileManager.removeItem(at: tempURL)
        }
        try data.write(to: tempURL, options: .atomic)
        if fileManager.fileExists(atPath: destinationURL.path) {
            _ = try fileManager.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fileManager.moveItem(at: tempURL, to: destinationURL)
        }
    }
}

final class LocalUserMemoryStore: UserMemoryStoreProtocol {
    static let shared = LocalUserMemoryStore()

    private let fileManager: FileManager
    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let base = appSupport.appendingPathComponent("APIClient", isDirectory: true)
        self.fileURL = base.appendingPathComponent("user_long_term_memory.json")
        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder.dateDecodingStrategy = .iso8601
        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func load() throws -> UserLongTermMemory {
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return UserLongTermMemory()
        }
        let data = try Data(contentsOf: fileURL)
        return try decoder.decode(UserLongTermMemory.self, from: data)
    }

    func save(_ memory: UserLongTermMemory) throws {
        let data = try encoder.encode(memory)
        try atomicWrite(data: data, to: fileURL)
    }

    private func atomicWrite(data: Data, to destinationURL: URL) throws {
        let tempURL = destinationURL.appendingPathExtension("tmp")
        if fileManager.fileExists(atPath: tempURL.path) {
            try fileManager.removeItem(at: tempURL)
        }
        try data.write(to: tempURL, options: .atomic)
        if fileManager.fileExists(atPath: destinationURL.path) {
            _ = try fileManager.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fileManager.moveItem(at: tempURL, to: destinationURL)
        }
    }
}

