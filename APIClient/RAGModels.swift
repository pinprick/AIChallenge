import Foundation

enum RAGStrategy: String, Codable, CaseIterable, Identifiable {
    case fixed
    case structured

    var id: String { rawValue }

    var title: String {
        rawValue.capitalized
    }
}

struct RAGHealthResponse: Codable {
    let payload: [String: RawJSONValue]

    init(payload: [String: RawJSONValue]) {
        self.payload = payload
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        payload = try container.decode([String: RawJSONValue].self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(payload)
    }

    var status: String? {
        payload["status"]?.stringValue
    }

    var prettyPrinted: String {
        RawJSONValue.object(payload).prettyPrintedString() ?? "{}"
    }
}

struct RAGBuildIndexRequest: Codable {
    let strategy: RAGStrategy
}

struct RAGBuildIndexResponse: Codable {
    let status: String?
    let strategy: String?
    let stats: RAGChunkStats?
    let payload: [String: RawJSONValue]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let payload = try container.decode([String: RawJSONValue].self)
        self.payload = payload
        self.status = payload["status"]?.stringValue
        self.strategy = payload["strategy"]?.stringValue
        self.stats = payload["stats"].flatMap { value in
            guard let object = value.objectValue else { return nil }
            return RAGChunkStats(payload: object)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(payload)
    }

    var prettyPrinted: String {
        RawJSONValue.object(payload).prettyPrintedString() ?? "{}"
    }
}

struct RAGCompareResponse: Codable {
    let fixed: RAGChunkStats?
    let structured: RAGChunkStats?
    let payload: [String: RawJSONValue]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let payload = try container.decode([String: RawJSONValue].self)
        self.payload = payload
        self.fixed = payload["fixed"].flatMap { value in
            guard let object = value.objectValue else { return nil }
            return RAGChunkStats(payload: object)
        }
        self.structured = payload["structured"].flatMap { value in
            guard let object = value.objectValue else { return nil }
            return RAGChunkStats(payload: object)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(payload)
    }
}

struct RAGChunkStats: Codable {
    let chunksCount: Int?
    let avgChunkChars: Double?
    let minChunkChars: Int?
    let maxChunkChars: Int?
    let payload: [String: RawJSONValue]

    init(payload: [String: RawJSONValue]) {
        self.payload = payload
        self.chunksCount = payload["chunks_count"]?.intValue
        self.avgChunkChars = payload["avg_chunk_chars"]?.doubleValue
        self.minChunkChars = payload["min_chunk_chars"]?.intValue
        self.maxChunkChars = payload["max_chunk_chars"]?.intValue
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let payload = try container.decode([String: RawJSONValue].self)
        self.init(payload: payload)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(payload)
    }
}

struct RAGSearchRequest: Codable {
    let query: String
    let topK: Int
    let strategy: RAGStrategy?

    enum CodingKeys: String, CodingKey {
        case query
        case topK = "top_k"
        case strategy
    }
}

struct RAGSearchResponse: Codable {
    let results: [RAGSearchResult]

    init(results: [RAGSearchResult]) {
        self.results = results
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        results = try container.decodeIfPresent([RAGSearchResult].self, forKey: .results) ?? []
    }
}

struct RAGSearchResult: Codable, Identifiable {
    let text: String
    let score: Double
    let source: String
    let title: String
    let section: String
    let chunkID: String
    let strategy: RAGStrategy

    var id: String {
        chunkID.isEmpty ? "\(source)|\(title)|\(section)|\(score)" : chunkID
    }

    enum CodingKeys: String, CodingKey {
        case text
        case score
        case source
        case title
        case section
        case chunkID = "chunk_id"
        case strategy
    }

    init(
        text: String,
        score: Double,
        source: String,
        title: String,
        section: String,
        chunkID: String,
        strategy: RAGStrategy
    ) {
        self.text = text
        self.score = score
        self.source = source
        self.title = title
        self.section = section
        self.chunkID = chunkID
        self.strategy = strategy
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        score = try container.decodeIfPresent(Double.self, forKey: .score) ?? 0
        source = try container.decodeIfPresent(String.self, forKey: .source) ?? ""
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        section = try container.decodeIfPresent(String.self, forKey: .section) ?? ""
        chunkID = try container.decodeIfPresent(String.self, forKey: .chunkID) ?? ""
        strategy = try container.decodeIfPresent(RAGStrategy.self, forKey: .strategy) ?? .fixed
    }
}

extension RawJSONValue {
    var intValue: Int? {
        switch self {
        case .number(let value):
            return Int(value)
        case .string(let value):
            return Int(value)
        default:
            return nil
        }
    }
}
