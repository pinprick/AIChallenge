# LLM Providers

This app now talks to language models through a provider-agnostic `LLMClient` layer.

## Architecture

- `LLMProvider.swift` defines the shared provider boundary:
  - `LLMClient`
  - `LLMRequest`
  - `LLMResponse`
  - `LLMUsage`
  - `LLMCapabilities`
  - `LLMEndpointConfiguration`
- `OpenAIClient.swift` remains the existing OpenAI-backed implementation and now conforms to `LLMClient`.
- `LocalLLMClient.swift` adds a second provider for a configurable HTTP backend.
- `AppLLMClient` resolves the active provider from settings and routes requests without changing agent/business logic.

## Provider Selection

The active provider is selected in Settings:

- `OpenAI`
- `Custom HTTP`

The composition root creates a single `AppLLMClient`, and upper layers depend on `LLMClient` instead of OpenAI transport types.

## Configuration

### OpenAI

- Provider: `OpenAI`
- Model: selected from the existing OpenAI model list
- API key: stored in Keychain

### Custom HTTP

- Provider: `Custom HTTP`
- Base URL: any reachable host, for example:
  - `http://127.0.0.1:11434`
  - `http://localhost:11434`
  - `http://192.168.1.25:8080`
  - `https://my-remote-llm.example.com`
- Model: free-form text field
- Bearer token: optional

Defaults:

- Base URL: `http://127.0.0.1:11434`
- Model: `llama3.2:3b`

Supported API shapes:

- OpenAI-compatible `POST /v1/chat/completions`
- Ollama-compatible `POST /api/generate`

If you enter only a host URL, the app automatically appends `v1/chat/completions`.

## Capability Fallbacks

Providers do not have to support the same features.

- OpenAI keeps structured output, tool calling, and remote token counting.
- The custom HTTP provider currently uses plain chat generation and reports no tool-calling or remote token-counting support.
- Agent code checks capabilities and falls back gracefully instead of assuming every provider behaves like OpenAI.

## RAG Generation Selection

RAG chats now select generation separately from retrieval:

- retrieval stays local through the existing RAG server
- generation can be `Cloud Generation` or `Local Generation`

This switch lives in the per-chat `Chat Memory` screen, so the normal cloud chat flow remains unchanged.

## Why This Supports Future Remote Deployment

Upper layers never assume `localhost`.

- The provider configuration only knows about a generic `baseURL`.
- The same `LocalLLMClient` works for loopback, LAN, and cloud endpoints.
- Moving the backend from a local machine to a hosted service only requires updating configuration, not agent logic.
