import Foundation

final class FileChatStore: ChatStoreProtocol {
    private struct IndexFile: Codable {
        var chats: [ChatSummary]
    }

    private let fileManager: FileManager
    private let baseURL: URL
    private let chatsDirectoryURL: URL
    private let indexFileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager

        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let appDirectory = appSupport.appendingPathComponent("APIClient", isDirectory: true)

        self.baseURL = appDirectory
        self.chatsDirectoryURL = appDirectory.appendingPathComponent("chats", isDirectory: true)
        self.indexFileURL = appDirectory.appendingPathComponent("chats_index.json")

        self.encoder = JSONEncoder()
        self.decoder = JSONDecoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder.dateDecodingStrategy = .iso8601

        try? createDirectoriesIfNeeded()
        try? createIndexIfNeeded()
    }

    func createChat(systemInstructions: String = "", projectId: UUID? = nil) throws -> Chat {
        var chat = Chat(projectId: projectId, systemInstructions: systemInstructions)
        chat.updatedAt = Date()

        try saveChatFile(chat)

        var index = try loadIndex()
        index.chats.insert(ChatSummary(chat: chat), at: 0)
        try saveIndex(index)

        return chat
    }

    func loadChats() throws -> [ChatSummary] {
        let index = try loadIndex()
        return index.chats.sorted { $0.updatedAt > $1.updatedAt }
    }

    func loadChat(id: UUID) throws -> Chat {
        let fileURL = chatFileURL(id: id)
        let data = try Data(contentsOf: fileURL)
        return try decoder.decode(Chat.self, from: data)
    }

    func save(chat: Chat) throws {
        try saveChatFile(chat)

        var index = try loadIndex()
        if let existingIndex = index.chats.firstIndex(where: { $0.id == chat.id }) {
            index.chats[existingIndex] = ChatSummary(chat: chat)
        } else {
            index.chats.append(ChatSummary(chat: chat))
        }

        index.chats.sort { $0.updatedAt > $1.updatedAt }
        try saveIndex(index)
    }

    func deleteChat(id: UUID) async throws {
        let fileURL = chatFileURL(id: id)
        if fileManager.fileExists(atPath: fileURL.path) {
            try fileManager.removeItem(at: fileURL)
        }

        var index = try loadIndex()
        index.chats.removeAll { $0.id == id }
        try saveIndex(index)
    }

    // MARK: - Internal persistence helpers

    private func createDirectoriesIfNeeded() throws {
        try fileManager.createDirectory(at: baseURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: chatsDirectoryURL, withIntermediateDirectories: true)
    }

    private func createIndexIfNeeded() throws {
        guard !fileManager.fileExists(atPath: indexFileURL.path) else { return }
        try saveIndex(IndexFile(chats: []))
    }

    private func loadIndex() throws -> IndexFile {
        try createDirectoriesIfNeeded()
        try createIndexIfNeeded()

        let data = try Data(contentsOf: indexFileURL)
        return try decoder.decode(IndexFile.self, from: data)
    }

    private func saveIndex(_ index: IndexFile) throws {
        let data = try encoder.encode(index)
        try atomicWrite(data: data, to: indexFileURL)
    }

    private func saveChatFile(_ chat: Chat) throws {
        try createDirectoriesIfNeeded()

        let data = try encoder.encode(chat)
        try atomicWrite(data: data, to: chatFileURL(id: chat.id))
    }

    private func chatFileURL(id: UUID) -> URL {
        chatsDirectoryURL.appendingPathComponent("\(id.uuidString).json")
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
