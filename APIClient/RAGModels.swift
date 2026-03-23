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
    let chunkSize: Int?
    let overlap: Int?

    enum CodingKeys: String, CodingKey {
        case strategy
        case chunkSize = "chunk_size"
        case overlap
    }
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
    let useQueryRewrite: Bool?
    let useRelevanceFilter: Bool?
    let topKBeforeFilter: Int?
    let topKAfterFilter: Int?
    let similarityThreshold: Double?

    enum CodingKeys: String, CodingKey {
        case query
        case topK = "top_k"
        case strategy
        case useQueryRewrite = "use_query_rewrite"
        case useRelevanceFilter = "use_relevance_filter"
        case topKBeforeFilter = "top_k_before_filter"
        case topKAfterFilter = "top_k_after_filter"
        case similarityThreshold = "similarity_threshold"
    }
}

struct RAGSearchResponse: Codable {
    let answer: String?
    let sources: [RAGGroundedSource]
    let quotes: [RAGGroundedQuote]
    let isInsufficientContext: Bool
    let bestScore: Double?
    let query: String?
    let rewrittenQuery: String?
    let retrieval: RetrievalDebugInfo?
    let results: [RAGSearchResult]
    let payload: [String: RawJSONValue]?

    init(
        answer: String? = nil,
        sources: [RAGGroundedSource] = [],
        quotes: [RAGGroundedQuote] = [],
        isInsufficientContext: Bool = false,
        bestScore: Double? = nil,
        query: String? = nil,
        rewrittenQuery: String? = nil,
        retrieval: RetrievalDebugInfo? = nil,
        results: [RAGSearchResult],
        payload: [String: RawJSONValue]? = nil
    ) {
        self.answer = answer
        self.sources = sources
        self.quotes = quotes
        self.isInsufficientContext = isInsufficientContext
        self.bestScore = bestScore
        self.query = query
        self.rewrittenQuery = rewrittenQuery
        self.retrieval = retrieval
        self.results = results
        self.payload = payload
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self) {
            answer = try container.decodeIfPresent(String.self, forKey: .answer)
            sources = try container.decodeIfPresent([RAGGroundedSource].self, forKey: .sources) ?? []
            quotes = try container.decodeIfPresent([RAGGroundedQuote].self, forKey: .quotes) ?? []
            isInsufficientContext = try container.decodeIfPresent(Bool.self, forKey: .isInsufficientContext) ?? false
            bestScore = try container.decodeIfPresent(Double.self, forKey: .bestScore)
            query = try container.decodeIfPresent(String.self, forKey: .query)
            rewrittenQuery = try container.decodeIfPresent(String.self, forKey: .rewrittenQuery)
            retrieval = try container.decodeIfPresent(RetrievalDebugInfo.self, forKey: .retrieval)
            results = try container.decodeIfPresent([RAGSearchResult].self, forKey: .results) ?? []
            payload = nil
            return
        }

        let singleValue = try decoder.singleValueContainer()
        if let payload = try? singleValue.decode([String: RawJSONValue].self) {
            self.payload = payload
            answer = payload["answer"]?.stringValue
            sources = payload["sources"]?.decodeArray([RAGGroundedSource].self) ?? []
            quotes = payload["quotes"]?.decodeArray([RAGGroundedQuote].self) ?? []
            isInsufficientContext = payload["is_insufficient_context"]?.boolCoercedValue ?? false
            bestScore = payload["best_score"]?.doubleValue
            query = payload["query"]?.stringValue
            rewrittenQuery = payload["rewritten_query"]?.stringValue
            retrieval = payload["retrieval"].flatMap {
                guard let object = $0.objectValue else { return nil }
                return RetrievalDebugInfo(payload: object)
            }
            results = payload["results"]?.decodeArray([RAGSearchResult].self) ?? []
        } else if let results = try? singleValue.decode([RAGSearchResult].self) {
            answer = nil
            sources = []
            quotes = []
            isInsufficientContext = false
            bestScore = nil
            query = nil
            rewrittenQuery = nil
            retrieval = nil
            self.results = results
            payload = nil
        } else {
            answer = nil
            sources = []
            quotes = []
            isInsufficientContext = false
            bestScore = nil
            query = nil
            rewrittenQuery = nil
            retrieval = nil
            results = []
            payload = nil
        }
    }

    enum CodingKeys: String, CodingKey {
        case answer
        case sources
        case quotes
        case isInsufficientContext = "is_insufficient_context"
        case bestScore = "best_score"
        case query
        case rewrittenQuery = "rewritten_query"
        case retrieval
        case results
    }

    var hasGrounding: Bool {
        isInsufficientContext || (!sources.isEmpty && !quotes.isEmpty)
    }

    var groundingValidationIssues: [String] {
        guard !isInsufficientContext else { return [] }

        var issues: [String] = []
        var chunksByID: [String: RAGSearchResult] = [:]
        var duplicateChunkIDs: Set<String> = []
        for result in results {
            let chunkID = result.chunkID.trimmingCharacters(in: .whitespacesAndNewlines)
            if chunkID.isEmpty {
                issues.append("Retrieved chunk is missing chunk_id")
                continue
            }
            if chunksByID[chunkID] != nil {
                duplicateChunkIDs.insert(chunkID)
                continue
            }
            chunksByID[chunkID] = result
        }
        if !duplicateChunkIDs.isEmpty {
            let joined = duplicateChunkIDs.sorted().joined(separator: ", ")
            issues.append("Duplicate retrieved chunk_id values: \(joined)")
        }

        if sources.isEmpty {
            issues.append("Missing grounded sources")
        }
        if quotes.isEmpty {
            issues.append("Missing grounded quotes")
        }

        for source in sources where chunksByID[source.chunkID] == nil {
            issues.append("Unknown source chunk_id: \(source.chunkID)")
        }

        for quote in quotes {
            guard let chunk = chunksByID[quote.chunkID] else {
                issues.append("Unknown quote chunk_id: \(quote.chunkID)")
                continue
            }
            if !chunk.text.contains(quote.text) {
                issues.append("Quote is not a substring of chunk \(quote.chunkID)")
            }
        }

        return issues
    }
}

struct RAGGroundedSource: Codable, Identifiable {
    let source: String
    let section: String
    let chunkID: String

    var id: String { chunkID }

    enum CodingKeys: String, CodingKey {
        case source
        case section
        case chunkID = "chunk_id"
    }
}

struct RAGGroundedQuote: Codable, Identifiable {
    let chunkID: String
    let text: String

    var id: String { "\(chunkID)|\(text)" }

    enum CodingKeys: String, CodingKey {
        case chunkID = "chunk_id"
        case text
    }
}

struct RAGGroundedAnswerPayload: Codable {
    let answer: String

    enum CodingKeys: String, CodingKey {
        case answer
    }
}

struct RetrievalDebugInfo: Codable {
    let topKBeforeFilter: Int?
    let topKAfterFilter: Int?
    let similarityThreshold: Double?
    let filterEnabled: Bool?
    let rewriteEnabled: Bool?
    let retrievedCountBeforeFilter: Int?
    let retrievedCountAfterFilter: Int?
    let insufficiencyThreshold: Double?
    let bestScore: Double?
    let payload: [String: RawJSONValue]

    init(payload: [String: RawJSONValue]) {
        self.payload = payload
        topKBeforeFilter = payload["top_k_before_filter"]?.intValue
        topKAfterFilter = payload["top_k_after_filter"]?.intValue
        similarityThreshold = payload["similarity_threshold"]?.doubleValue
        filterEnabled = payload["filter_enabled"]?.boolCoercedValue
            ?? payload["use_relevance_filter"]?.boolCoercedValue
        rewriteEnabled = payload["rewrite_enabled"]?.boolCoercedValue
            ?? payload["use_query_rewrite"]?.boolCoercedValue
        retrievedCountBeforeFilter = payload["retrieved_count_before_filter"]?.intValue
        retrievedCountAfterFilter = payload["retrieved_count_after_filter"]?.intValue
        insufficiencyThreshold = payload["insufficiency_threshold"]?.doubleValue
        bestScore = payload["best_score"]?.doubleValue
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

struct CompareRetrievalRequest: Codable {
    let query: String
    let topK: Int?
    let strategy: RAGStrategy?
    let topKBeforeFilter: Int?
    let topKAfterFilter: Int?
    let similarityThreshold: Double?

    enum CodingKeys: String, CodingKey {
        case query
        case topK = "top_k"
        case strategy
        case topKBeforeFilter = "top_k_before_filter"
        case topKAfterFilter = "top_k_after_filter"
        case similarityThreshold = "similarity_threshold"
    }
}

struct CompareRetrievalResponse: Codable {
    let modes: [RetrievalModeResult]
    let payload: [String: RawJSONValue]?

    init(modes: [RetrievalModeResult], payload: [String: RawJSONValue]? = nil) {
        self.modes = modes
        self.payload = payload
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self) {
            modes = try container.decodeIfPresent([RetrievalModeResult].self, forKey: .modes) ?? []
            payload = nil
            return
        }

        let singleValue = try decoder.singleValueContainer()
        if let payload = try? singleValue.decode([String: RawJSONValue].self) {
            self.payload = payload

            if let modes = payload["modes"]?.decodeArray([RetrievalModeResult].self) {
                self.modes = modes
                return
            }

            let fallbackModes = payload.compactMap { key, value -> RetrievalModeResult? in
                guard let object = value.objectValue else { return nil }
                return RetrievalModeResult(mode: key, payload: object)
            }
            self.modes = fallbackModes.sorted { $0.mode < $1.mode }
        } else {
            modes = []
            payload = nil
        }
    }

    enum CodingKeys: String, CodingKey {
        case modes
    }
}

struct RetrievalModeResult: Codable, Identifiable {
    let mode: String
    let label: String?
    let query: String?
    let rewrittenQuery: String?
    let retrieval: RetrievalDebugInfo?
    let results: [RAGSearchResult]
    let summary: String?
    let payload: [String: RawJSONValue]?

    var id: String { mode }

    init(
        mode: String,
        label: String? = nil,
        query: String? = nil,
        rewrittenQuery: String? = nil,
        retrieval: RetrievalDebugInfo? = nil,
        results: [RAGSearchResult] = [],
        summary: String? = nil,
        payload: [String: RawJSONValue]? = nil
    ) {
        self.mode = mode
        self.label = label
        self.query = query
        self.rewrittenQuery = rewrittenQuery
        self.retrieval = retrieval
        self.results = results
        self.summary = summary
        self.payload = payload
    }

    init(mode: String, payload: [String: RawJSONValue]) {
        self.mode = mode
        self.label = payload["label"]?.stringValue
        self.query = payload["query"]?.stringValue
        self.rewrittenQuery = payload["rewritten_query"]?.stringValue
        self.retrieval = payload["retrieval"].flatMap {
            guard let object = $0.objectValue else { return nil }
            return RetrievalDebugInfo(payload: object)
        }
        self.results = payload["results"]?.decodeArray([RAGSearchResult].self) ?? []
        self.summary = payload["summary"]?.stringValue
        self.payload = payload
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: CodingKeys.self) {
            self.init(
                mode: try container.decodeIfPresent(String.self, forKey: .mode) ?? "unknown",
                label: try container.decodeIfPresent(String.self, forKey: .label),
                query: try container.decodeIfPresent(String.self, forKey: .query),
                rewrittenQuery: try container.decodeIfPresent(String.self, forKey: .rewrittenQuery),
                retrieval: try container.decodeIfPresent(RetrievalDebugInfo.self, forKey: .retrieval),
                results: try container.decodeIfPresent([RAGSearchResult].self, forKey: .results) ?? [],
                summary: try container.decodeIfPresent(String.self, forKey: .summary),
                payload: nil
            )
            return
        }

        let singleValue = try decoder.singleValueContainer()
        let payload = try singleValue.decode([String: RawJSONValue].self)
        self.init(mode: payload["mode"]?.stringValue ?? "unknown", payload: payload)
    }

    enum CodingKeys: String, CodingKey {
        case mode
        case label
        case query
        case rewrittenQuery = "rewritten_query"
        case retrieval
        case results
        case summary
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
    let rootDocumentID: String?
    let parentID: String?
    let nodeID: String?
    let nodeKind: String?
    let matchedChunkID: String?
    let matchedChunkText: String?
    let expansionMode: String?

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
        case rootDocumentID = "root_document_id"
        case parentID = "parent_id"
        case nodeID = "node_id"
        case nodeKind = "node_kind"
        case matchedChunkID = "matched_chunk_id"
        case matchedChunkText = "matched_chunk_text"
        case expansionMode = "expansion_mode"
    }

    init(
        text: String,
        score: Double,
        source: String,
        title: String,
        section: String,
        chunkID: String,
        strategy: RAGStrategy,
        rootDocumentID: String? = nil,
        parentID: String? = nil,
        nodeID: String? = nil,
        nodeKind: String? = nil,
        matchedChunkID: String? = nil,
        matchedChunkText: String? = nil,
        expansionMode: String? = nil
    ) {
        self.text = text
        self.score = score
        self.source = source
        self.title = title
        self.section = section
        self.chunkID = chunkID
        self.strategy = strategy
        self.rootDocumentID = rootDocumentID
        self.parentID = parentID
        self.nodeID = nodeID
        self.nodeKind = nodeKind
        self.matchedChunkID = matchedChunkID
        self.matchedChunkText = matchedChunkText
        self.expansionMode = expansionMode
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
        rootDocumentID = try container.decodeIfPresent(String.self, forKey: .rootDocumentID)
        parentID = try container.decodeIfPresent(String.self, forKey: .parentID)
        nodeID = try container.decodeIfPresent(String.self, forKey: .nodeID)
        nodeKind = try container.decodeIfPresent(String.self, forKey: .nodeKind)
        matchedChunkID = try container.decodeIfPresent(String.self, forKey: .matchedChunkID)
        matchedChunkText = try container.decodeIfPresent(String.self, forKey: .matchedChunkText)
        expansionMode = try container.decodeIfPresent(String.self, forKey: .expansionMode)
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

    var boolCoercedValue: Bool? {
        switch self {
        case .bool(let value):
            return value
        case .string(let value):
            switch value.lowercased() {
            case "true", "1", "yes", "on":
                return true
            case "false", "0", "no", "off":
                return false
            default:
                return nil
            }
        case .number(let value):
            return value != 0
        default:
            return nil
        }
    }

    func decodeArray<T: Decodable>(_ type: T.Type) -> T? {
        guard let data = try? jsonData() else { return nil }
        let decoder = JSONDecoder()
        return try? decoder.decode(T.self, from: data)
    }
}
