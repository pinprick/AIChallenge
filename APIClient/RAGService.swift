import Foundation

protocol RAGServicing: Sendable {
    func health() async throws -> RAGHealthResponse
    func buildIndex(strategy: RAGStrategy) async throws -> RAGBuildIndexResponse
    func compare() async throws -> RAGCompareResponse
    func search(request: RAGSearchRequest) async throws -> RAGSearchResponse
}

enum RAGServiceError: LocalizedError {
    case invalidBaseURL
    case emptyQuery
    case invalidResponse
    case serverError(statusCode: Int, body: String?)
    case decodingFailed
    case transport(Error)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "Invalid RAG service base URL."
        case .emptyQuery:
            return "Search query cannot be empty."
        case .invalidResponse:
            return "Invalid response from RAG service."
        case .serverError(let statusCode, let body):
            if let body, !body.isEmpty {
                return "RAG service returned HTTP \(statusCode): \(body)"
            }
            return "RAG service returned HTTP \(statusCode)."
        case .decodingFailed:
            return "Failed to decode RAG service response."
        case .transport(let error):
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain,
               nsError.code == NSURLErrorTimedOut {
                return "RAG service request timed out."
            }
            return error.localizedDescription
        }
    }
}

final class RAGService: RAGServicing, @unchecked Sendable {
    private let session: URLSession
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let baseURLProvider: @Sendable () -> String

    init(
        session: URLSession = .shared,
        baseURLProvider: @escaping @Sendable () -> String = { AppSettings.ragBaseURL() }
    ) {
        self.session = session
        self.baseURLProvider = baseURLProvider

        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        self.decoder = decoder
    }

    func health() async throws -> RAGHealthResponse {
        try await sendWithoutBody(path: "health", method: "GET")
    }

    func buildIndex(strategy: RAGStrategy) async throws -> RAGBuildIndexResponse {
        try await send(path: "build-index", method: "POST", body: RAGBuildIndexRequest(strategy: strategy))
    }

    func compare() async throws -> RAGCompareResponse {
        try await sendWithoutBody(path: "compare", method: "GET")
    }

    func search(request: RAGSearchRequest) async throws -> RAGSearchResponse {
        let trimmed = request.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw RAGServiceError.emptyQuery
        }

        let clampedTopK = min(max(request.topK, 1), 50)
        let normalizedRequest = RAGSearchRequest(
            query: trimmed,
            topK: clampedTopK,
            strategy: request.strategy
        )
        return try await send(path: "search", method: "POST", body: normalizedRequest)
    }

    private func send<Response: Decodable, Body: Encodable>(
        path: String,
        method: String,
        body: Body?
    ) async throws -> Response {
        let request = try makeRequest(path: path, method: method, body: body)
        debugLog("request \(method) \(request.url?.absoluteString ?? path)")

        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw RAGServiceError.invalidResponse
            }

            guard (200...299).contains(httpResponse.statusCode) else {
                let bodyText = String(data: data, encoding: .utf8)
                debugLog("response \(httpResponse.statusCode) \(bodyText ?? "<empty>")")
                throw RAGServiceError.serverError(statusCode: httpResponse.statusCode, body: bodyText)
            }

            do {
                let decoded = try decoder.decode(Response.self, from: data)
                debugLog("response \(httpResponse.statusCode) decoded as \(Response.self)")
                return decoded
            } catch {
                let bodyText = String(data: data, encoding: .utf8) ?? "<non-utf8>"
                debugLog("decoding_failed \(error.localizedDescription)")
                debugLog("decoding_body \(bodyText)")
                throw RAGServiceError.decodingFailed
            }
        } catch let error as RAGServiceError {
            throw error
        } catch {
            debugLog("transport_failed \(error.localizedDescription)")
            throw RAGServiceError.transport(error)
        }
    }

    private func sendWithoutBody<Response: Decodable>(
        path: String,
        method: String
    ) async throws -> Response {
        try await send(path: path, method: method, body: Optional<EmptyObject>.none)
    }

    private func makeRequest<Body: Encodable>(
        path: String,
        method: String,
        body: Body?
    ) throws -> URLRequest {
        let trimmed = baseURLProvider().trimmingCharacters(in: .whitespacesAndNewlines)
        guard let baseURL = URL(string: trimmed) else {
            throw RAGServiceError.invalidBaseURL
        }

        let url = baseURL.appendingPathComponent(path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try encoder.encode(body)
        }

        return request
    }

    private func debugLog(_ message: String) {
        guard AppSettings.verboseLogging() else { return }
        print("🗂️ RAG \(message)")
    }
}
