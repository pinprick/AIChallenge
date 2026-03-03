import Foundation

protocol ChatStoreProtocol {
    func createChat(systemInstructions: String, projectId: UUID?) throws -> Chat
    func loadChats() throws -> [ChatSummary]
    func loadChat(id: UUID) throws -> Chat
    func save(chat: Chat) throws
    func deleteChat(id: UUID) async throws
}
