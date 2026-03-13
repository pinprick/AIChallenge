import Foundation

struct SearchItem: Decodable, Hashable {
    let title: String
    let snippet: String
}

struct SearchToolResponse: Decodable, Hashable {
    let query: String
    let count: Int
    let items: [SearchItem]
    let text: String
}

struct SummarizeToolResponse: Decodable, Hashable {
    let summary: String
    let originalLength: Int
    let summaryLength: Int
    let sentenceCount: Int
    let usedSentences: Int

    private enum CodingKeys: String, CodingKey {
        case summary
        case originalLength
        case original_length
        case summaryLength
        case summary_length
        case sentenceCount
        case sentence_count
        case usedSentences
        case used_sentences
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        summary = try container.decode(String.self, forKey: .summary)
        originalLength = try container.decodeIfPresent(Int.self, forKey: .originalLength)
            ?? container.decode(Int.self, forKey: .original_length)
        summaryLength = try container.decodeIfPresent(Int.self, forKey: .summaryLength)
            ?? container.decode(Int.self, forKey: .summary_length)
        sentenceCount = try container.decodeIfPresent(Int.self, forKey: .sentenceCount)
            ?? container.decode(Int.self, forKey: .sentence_count)
        usedSentences = try container.decodeIfPresent(Int.self, forKey: .usedSentences)
            ?? container.decode(Int.self, forKey: .used_sentences)
    }
}

struct SaveToFileToolResponse: Decodable, Hashable {
    let filename: String
    let path: String
    let bytesWritten: Int

    private enum CodingKeys: String, CodingKey {
        case filename
        case path
        case bytesWritten
        case bytes_written
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        filename = try container.decode(String.self, forKey: .filename)
        path = try container.decode(String.self, forKey: .path)
        bytesWritten = try container.decodeIfPresent(Int.self, forKey: .bytesWritten)
            ?? container.decode(Int.self, forKey: .bytes_written)
    }
}

enum PipelineStepStatus: String {
    case pending
    case running
    case success
    case failed
}

struct PipelineExecutionLogItem: Identifiable, Hashable {
    let id: String
    let title: String
    let toolName: String
    var status: PipelineStepStatus
    var inputPreview: String
    var outputPreview: String
    var errorMessage: String?
}

struct PipelineContext: Hashable {
    let query: String
    var searchResponse: SearchToolResponse?
    var searchText: String?
    var summaryResponse: SummarizeToolResponse?
    var summaryText: String?
    var generatedFilename: String?
    var saveResponse: SaveToFileToolResponse?
    var savedFilePath: String?
    var bytesWritten: Int?
}

struct PipelineRunResult {
    let context: PipelineContext
    let logs: [PipelineExecutionLogItem]
}

struct PipelineStepExecution {
    let updatedContext: PipelineContext
    let outputPreview: String
}

struct PipelineStep {
    let id: String
    let title: String
    let toolName: String
    let makeInputPreview: (PipelineContext) -> String
    let execute: (PipelineContext) async throws -> PipelineStepExecution
}

enum PipelineRunnerError: LocalizedError, Equatable {
    case emptyQuery
    case missingSearchText
    case missingSummaryText

    var errorDescription: String? {
        switch self {
        case .emptyQuery:
            return "Query must not be empty."
        case .missingSearchText:
            return "Search step did not return text for summarization."
        case .missingSummaryText:
            return "Summarize step did not return summary text for file saving."
        }
    }
}

enum PipelineDemoScreenState {
    case idle
    case running
    case success
    case failure(String)
}
