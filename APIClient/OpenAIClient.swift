import Foundation

protocol OpenAIClientProtocol {
    func sendMessage(input: String, apiKey: String) async throws -> String
}

enum OpenAIClientError: Error {
    case invalidURL
    case requestFailed
    case decodingFailed
    case missingOutput
    case apiError(String)
}

extension OpenAIClientError {
    var userMessage: String {
        switch self {
        case .invalidURL:
            return "Invalid API URL."
        case .requestFailed:
            return "Network request failed. Check your internet connection and try again."
        case .decodingFailed:
            return "Failed to decode server response."
        case .missingOutput:
            return "Response did not contain any assistant text."
        case .apiError(let message):
            return "API error: \(message)"
        }
    }
}

struct OpenAIClient: OpenAIClientProtocol {
    private struct OpenAIRequest: Encodable {
        let model: String
        let input: String
    }

    private struct OpenAIResponse: Decodable {
        struct Output: Decodable {
            struct Content: Decodable {
                let text: String
            }
            let content: [Content]
        }

        let output: [Output]
    }

    private struct OpenAIErrorResponse: Decodable {
        struct APIError: Decodable {
            let message: String
        }
        let error: APIError
    }

    func sendMessage(input: String, apiKey: String) async throws -> String {
        guard let url = URL(string: "https://api.openai.com/v1/responses") else {
            throw OpenAIClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = OpenAIRequest(model: "gpt-4o-mini", input: input)
        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            if let apiError = try? JSONDecoder().decode(OpenAIErrorResponse.self, from: data) {
                throw OpenAIClientError.apiError(apiError.error.message)
            } else {
                throw OpenAIClientError.requestFailed
            }
        }

        let decoded = try JSONDecoder().decode(OpenAIResponse.self, from: data)

        let texts: [String] = decoded.output.flatMap { output in
            output.content.map { $0.text }
        }

        guard !texts.isEmpty else {
            throw OpenAIClientError.missingOutput
        }

        return texts.joined(separator: "\n\n")
    }
}