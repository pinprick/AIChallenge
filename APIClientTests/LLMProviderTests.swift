import Foundation
import Testing
@testable import APIClient

struct LLMProviderTests {
    @Test func factoryReturnsExpectedProviderImplementation() {
        let factory = LLMClientFactory(session: .shared)

        let openAIClient = factory.makeClient(
            configuration: LLMEndpointConfiguration(
                providerKind: .openAI,
                model: OpenAIModel.gpt52.rawValue
            )
        )
        #expect(openAIClient is OpenAIClient)

        let localClient = factory.makeClient(
            configuration: LLMEndpointConfiguration(
                providerKind: .localHTTP,
                model: "llama3.1",
                baseURL: URL(string: "http://127.0.0.1:11434")
            )
        )
        #expect(localClient is LocalLLMClient)
    }

    @Test func localHTTPClientMapsSimpleChatResponse() async throws {
        let session = makeStubSession(
            statusCode: 200,
            json: """
            {
              "choices": [
                {
                  "message": {
                    "content": "local reply"
                  }
                }
              ],
              "usage": {
                "input_tokens": 12,
                "output_tokens": 4
              }
            }
            """
        )

        let client = LocalLLMClient(
            configuration: LLMEndpointConfiguration(
                providerKind: .localHTTP,
                model: "llama3.1",
                baseURL: URL(string: "http://127.0.0.1:11434")
            ),
            session: session
        )

        let response = try await client.send(
            request: LLMRequest(
                model: "llama3.1",
                input: .conversation([Message(role: .user, content: "hello")]),
                apiKey: nil,
                options: .init()
            )
        )

        #expect(response.text == "local reply")
        #expect(response.usage.inputTokens == 12)
        #expect(response.usage.outputTokens == 4)
    }

    private func makeStubSession(statusCode: Int, json: String) -> URLSession {
        StubURLProtocol.responseData = Data(json.utf8)
        StubURLProtocol.statusCode = statusCode

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private final class StubURLProtocol: URLProtocol {
    static var responseData = Data()
    static var statusCode = 200

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "http://localhost")!,
            statusCode: Self.statusCode,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseData)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
