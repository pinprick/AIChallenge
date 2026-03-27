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

    @Test func appClientRoutesOpenAIRequestsToOpenAITransport() async throws {
        let session = makeStubSession(
            statusCode: 200,
            json: """
            {
              "output": [
                {
                  "content": [
                    { "text": "openai reply" }
                  ]
                }
              ],
              "usage": {
                "input_tokens": 10,
                "output_tokens": 3
              }
            }
            """
        )

        let client = AppLLMClient(
            configurationProvider: {
                LLMEndpointConfiguration(
                    providerKind: .openAI,
                    model: OpenAIModel.gpt52.rawValue,
                    apiKey: "test-key"
                )
            },
            factory: LLMClientFactory(session: session)
        )

        _ = try await client.send(
            request: LLMRequest(
                model: OpenAIModel.gpt52.rawValue,
                input: .conversation([Message(role: .user, content: "hello")]),
                apiKey: "test-key",
                options: .init(maxOutputTokens: 128, temperature: 0.2, topP: 0.9)
            )
        )

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.host == "api.openai.com")
        #expect(request.url?.path == "/v1/responses")
    }

    @Test func appClientRoutesLocalRequestsToLocalTransport() async throws {
        let session = makeStubSession(
            statusCode: 200,
            json: """
            {
              "message": {
                "content": "local reply"
              },
              "usage": {
                "input_tokens": 8,
                "output_tokens": 2
              }
            }
            """
        )

        let client = AppLLMClient(
            configurationProvider: {
                LLMEndpointConfiguration(
                    providerKind: .localHTTP,
                    model: "llama3.1",
                    baseURL: URL(string: "http://127.0.0.1:11434")
                )
            },
            factory: LLMClientFactory(session: session)
        )

        _ = try await client.send(
            request: LLMRequest(
                model: "llama3.1",
                input: .conversation([Message(role: .user, content: "hello")]),
                apiKey: nil,
                options: .init(
                    maxOutputTokens: 64,
                    temperature: 0.3,
                    topK: 20,
                    topP: 0.8,
                    repeatPenalty: 1.15,
                    contextWindow: 4096
                )
            )
        )

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.host == "127.0.0.1")
        #expect(request.url?.path == "/api/chat")
    }

    @Test func openAIPayloadContainsMessagesAndSupportedParams() async throws {
        let session = makeStubSession(
            statusCode: 200,
            json: """
            {
              "output": [
                {
                  "content": [
                    { "text": "ok" }
                  ]
                }
              ],
              "usage": {
                "input_tokens": 11,
                "output_tokens": 4
              }
            }
            """
        )

        let client = OpenAIClient(session: session)
        let messages = [
            Message(role: .system, content: "sys"),
            Message(role: .user, content: "hello"),
            Message(role: .assistant, content: "world")
        ]

        _ = try await client.send(
            request: LLMRequest(
                model: OpenAIModel.gpt52.rawValue,
                input: .conversation(messages),
                apiKey: "test-key",
                options: .init(maxOutputTokens: 256, temperature: 0.4, topP: 0.85)
            )
        )

        let json = try decodeRequestBodyJSON()
        #expect(json["model"] as? String == OpenAIModel.gpt52.rawValue)
        #expect(json["temperature"] as? Double == 0.4)
        #expect(json["top_p"] as? Double == 0.85)
        #expect(json["max_output_tokens"] as? Int == 256)
        #expect(json["top_k"] == nil)
        #expect(json["repeat_penalty"] == nil)
        let input = try #require(json["input"] as? [[String: Any]])
        #expect(input.count == 3)
        #expect(input[0]["role"] as? String == "system")
        #expect(input[1]["role"] as? String == "user")
        #expect(input[2]["role"] as? String == "assistant")
    }

    @Test func localOllamaChatPayloadContainsMappedOptionsAndRoles() async throws {
        let session = makeStubSession(
            statusCode: 200,
            json: """
            {
              "message": {
                "content": "ok"
              },
              "usage": {
                "input_tokens": 12,
                "output_tokens": 5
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

        _ = try await client.send(
            request: LLMRequest(
                model: "llama3.1",
                input: .conversation([
                    Message(role: .system, content: "sys"),
                    Message(role: .user, content: "hello"),
                    Message(role: .assistant, content: "prev")
                ]),
                apiKey: nil,
                options: .init(
                    maxOutputTokens: 200,
                    temperature: 0.5,
                    topK: 30,
                    topP: 0.92,
                    repeatPenalty: 1.05,
                    contextWindow: 8192
                )
            )
        )

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.path == "/api/chat")

        let json = try decodeRequestBodyJSON()
        let messages = try #require(json["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["system", "user", "assistant"])
        let options = try #require(json["options"] as? [String: Any])
        #expect(options["temperature"] as? Double == 0.5)
        #expect(options["num_predict"] as? Int == 200)
        #expect(options["top_k"] as? Int == 30)
        #expect(options["top_p"] as? Double == 0.92)
        #expect(options["repeat_penalty"] as? Double == 1.05)
        #expect(options["num_ctx"] as? Int == 8192)
    }

    @Test func localGenerateFallbackBuildsPromptWithoutDroppingRoles() async throws {
        let session = makeStubSession(
            statusCode: 200,
            json: """
            {
              "response": "ok",
              "usage": {
                "input_tokens": 14,
                "output_tokens": 3
              }
            }
            """
        )

        let client = LocalLLMClient(
            configuration: LLMEndpointConfiguration(
                providerKind: .localHTTP,
                model: "llama3.1",
                baseURL: URL(string: "http://127.0.0.1:11434/api/generate")
            ),
            session: session
        )

        _ = try await client.send(
            request: LLMRequest(
                model: "llama3.1",
                input: .conversation([
                    Message(role: .system, content: "sys"),
                    Message(role: .user, content: "hello"),
                    Message(role: .assistant, content: "prev")
                ]),
                apiKey: nil,
                options: .init(
                    maxOutputTokens: 42,
                    instructions: "developer layer",
                    temperature: 0.6,
                    topK: 10,
                    topP: 0.75,
                    repeatPenalty: 1.2,
                    contextWindow: 2048
                )
            )
        )

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.path == "/api/generate")

        let json = try decodeRequestBodyJSON()
        let prompt = try #require(json["prompt"] as? String)
        #expect(prompt.contains("System: sys"))
        #expect(prompt.contains("User: hello"))
        #expect(prompt.contains("Assistant: prev"))
        let options = try #require(json["options"] as? [String: Any])
        #expect(options["top_k"] as? Int == 10)
        #expect(options["top_p"] as? Double == 0.75)
        #expect(options["repeat_penalty"] as? Double == 1.2)
        #expect(options["num_ctx"] as? Int == 2048)
    }

    private func makeStubSession(statusCode: Int, json: String) -> URLSession {
        StubURLProtocol.responseData = Data(json.utf8)
        StubURLProtocol.statusCode = statusCode
        StubURLProtocol.lastRequest = nil

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func decodeRequestBodyJSON() throws -> [String: Any] {
        let request = try #require(StubURLProtocol.lastRequest)
        let body = try #require(request.httpBody)
        let object = try JSONSerialization.jsonObject(with: body)
        return try #require(object as? [String: Any])
    }
}

private final class StubURLProtocol: URLProtocol {
    static var responseData = Data()
    static var statusCode = 200
    static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lastRequest = request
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
