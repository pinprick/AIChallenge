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
  - `http://localhost:11434`
  - `http://192.168.1.25:8080`
  - `https://my-remote-llm.example.com`
- Model: free-form text field
- Bearer token: optional

The current local/custom provider appends `v1/chat/completions` to the configured base URL and isolates the request/response mapping inside `LocalLLMClient`.

## Capability Fallbacks

Providers do not have to support the same features.

- OpenAI keeps structured output, tool calling, and remote token counting.
- The custom HTTP provider currently uses plain chat generation and reports no tool-calling or remote token-counting support.
- Agent code checks capabilities and falls back gracefully instead of assuming every provider behaves like OpenAI.

## Why This Supports Future Remote Deployment

Upper layers never assume `localhost`.

- The provider configuration only knows about a generic `baseURL`.
- The same `LocalLLMClient` works for loopback, LAN, and cloud endpoints.
- Moving the backend from a local machine to a hosted service only requires updating configuration, not agent logic.
