import Foundation

enum FileTaskType: String, Codable, CaseIterable {
    case findUsages
    case updateDocs
    case generateFile
    case validateFiles
    case prepareDiff
}

struct FileTaskRequest: Codable, Hashable {
    let goal: String
    let taskType: FileTaskType
    let target: String?
    let moduleHint: String?
    let commandPrefix: String
}

struct FileSearchResult: Codable, Hashable, Identifiable {
    let id: String
    let path: String
    let line: Int
    let snippet: String
    let matchKind: String?

    init(
        id: String? = nil,
        path: String,
        line: Int,
        snippet: String,
        matchKind: String? = nil
    ) {
        self.path = path
        self.line = line
        self.snippet = snippet
        self.matchKind = matchKind
        self.id = id ?? "\(path):\(line):\(snippet)"
    }
}

struct FileAnalysisResult: Codable, Hashable {
    var summary: String
    var files: [String]
    var highlights: [String]
    var groupedFindings: [String]

    init(
        summary: String,
        files: [String] = [],
        highlights: [String] = [],
        groupedFindings: [String] = []
    ) {
        self.summary = summary
        self.files = files
        self.highlights = highlights
        self.groupedFindings = groupedFindings
    }
}

struct FileChangeSummary: Codable, Hashable {
    let path: String
    let changeType: String
    let summary: String
    let changedSections: [String]
    let diffPreview: String?
}

struct FileEditResult: Codable, Hashable {
    let path: String
    let updatedContent: String
    let changeSummary: FileChangeSummary
    let diff: String?
}

struct FileToolCallRecord: Codable, Hashable, Identifiable {
    let id: UUID
    let name: String
    let serverName: String?
    let argumentsSummary: String
    let resultSummary: String

    init(
        id: UUID = UUID(),
        name: String,
        serverName: String? = nil,
        argumentsSummary: String,
        resultSummary: String
    ) {
        self.id = id
        self.name = name
        self.serverName = serverName
        self.argumentsSummary = argumentsSummary
        self.resultSummary = resultSummary
    }
}

struct FileAssistantResult: Codable, Hashable {
    let request: FileTaskRequest
    let summary: String
    let analyzedFiles: [String]
    let toolCalls: [FileToolCallRecord]
    let searchResults: [FileSearchResult]
    let analysis: FileAnalysisResult
    let editResult: FileEditResult?
    let generatedAt: Date

    init(
        request: FileTaskRequest,
        summary: String,
        analyzedFiles: [String],
        toolCalls: [FileToolCallRecord],
        searchResults: [FileSearchResult],
        analysis: FileAnalysisResult,
        editResult: FileEditResult? = nil,
        generatedAt: Date = Date()
    ) {
        self.request = request
        self.summary = summary
        self.analyzedFiles = analyzedFiles
        self.toolCalls = toolCalls
        self.searchResults = searchResults
        self.analysis = analysis
        self.editResult = editResult
        self.generatedAt = generatedAt
    }
}
