# RAG Integration

This document describes how Retrieval-Augmented Generation (RAG) is currently integrated into the iOS app.

## Overview

The app integrates with an existing local RAG HTTP server and supports all current server endpoints:

- `GET /health`
- `POST /build-index`
- `GET /compare`
- `POST /search`

The iOS app does not build embeddings or indexes locally. It only calls the server and uses the returned retrieval results to enrich the LLM prompt when RAG is enabled for a chat.

## Main Components

- `RAGModels.swift`
  Typed DTOs for the RAG API.
- `RAGService.swift`
  URLSession-based async client for the RAG server.
- `RAGContextFormatter.swift`
  Formats retrieved chunks into a bounded prompt section.
- `RAGDebugView.swift`
  Manual debug UI for all RAG endpoints.
- `RAGResultDetailView.swift`
  Detail screen for a search result.

## Configuration

Global RAG configuration is stored in `AppSettings`:

- `ragBaseURL`
- `ragDefaultTopK`
- `ragDefaultStrategy`

These settings are editable in:

- `Settings` tab
- `RAG` section

The debug screen is opened from:

- `Settings` tab
- `RAG`
- `RAG Debug Tools`

## Per-Chat RAG Toggle

RAG is enabled per chat, not globally.

The chat model stores:

- `isRAGEnabled: Bool`
- `lastRAGContext: String?`

The toggle lives in:

- chat screen
- toolbar button `Memory`
- section `Knowledge Base`
- toggle `Use RAG`

When enabled, the chat screen also shows a small "RAG enabled for this chat" badge.

Because the value is stored inside `Chat`, it is persisted with the rest of the chat state and survives app restarts.

## Supported Endpoints

### 1. Health

`RAGService.health()` calls:

- `GET /health`

Used by the debug screen to confirm the RAG service is reachable.

### 2. Build Index

`RAGService.buildIndex(strategy:)` calls:

- `POST /build-index`

Request body:

```json
{
  "strategy": "fixed"
}
```

This is exposed in the debug UI so indexing can be triggered directly from the app.

### 3. Compare

`RAGService.compare()` calls:

- `GET /compare`

The debug screen renders the important stats for:

- `fixed`
- `structured`

### 4. Search

`RAGService.search(request:)` calls:

- `POST /search`

Request body:

```json
{
  "query": "your query",
  "top_k": 5,
  "strategy": null
}
```

Search is used in two places:

- manually in the debug screen
- automatically in the chat send pipeline when RAG is enabled for the chat

## Prompt Integration

RAG is integrated into the existing prompt assembly flow without replacing the current architecture.

Current flow:

1. User enters a message in the chat UI.
2. `ChatAgent.send(...)` starts the normal agent pipeline.
3. If `chat.isRAGEnabled == true`, the agent calls `RAGService.search(...)` before the LLM request.
4. Retrieved results are passed through `RAGContextFormatter`.
5. The formatter builds a separate prompt block:

```text
[KNOWLEDGE BASE CONTEXT]

Result 1
Source: ...
Title: ...
Section: ...
Strategy: ...
Relevance score: ...
Content:
...
```

6. `PromptAssembler` inserts that block as a separate `Knowledge Base Context` section.
7. The rest of the prompt pipeline stays unchanged.
8. The assembled prompt is then sent to the LLM as usual.

## Prompt Size Control

RAG context is intentionally bounded before it reaches the model:

- uses at most `ragDefaultTopK` results
- truncates each chunk to a limited number of characters
- caps the total formatted context size

This logic lives in:

- `RAGContextFormatter.swift`

## Error Handling

RAG failures should not break the normal chat flow.

Current behavior:

- invalid base URL -> typed `RAGServiceError.invalidBaseURL`
- empty search query -> typed `RAGServiceError.emptyQuery`
- non-200 response -> typed `RAGServiceError.serverError`
- timeout / transport failure -> typed `RAGServiceError.transport`
- decode failure -> typed `RAGServiceError.decodingFailed`

In the chat pipeline:

- RAG search errors are logged when verbose logging is enabled
- the app continues without RAG context
- the LLM request still goes through

In the debug UI:

- each section keeps its own state
- errors are shown inline
- one failed action does not clear unrelated sections

## Debug Screen Structure

`RAGDebugView` is organized into these sections:

1. `Service Configuration`
2. `Health`
3. `Build Index`
4. `Compare Strategies`
5. `Search`
6. `Search Results`

The screen is intended for manual testing of:

- service reachability
- indexing
- strategy comparison
- retrieval quality

Search results open a detail screen that shows:

- title
- source
- section
- chunk ID
- strategy
- score
- full chunk text

## Notes

- The app currently assumes the server already exists and follows the documented API.
- The app does not know how the server scans `documents`; that behavior is server-side.
- Prompt inspector can show the last assembled RAG context after a chat request has been sent.

## Files Touched By The Current Integration

- `AppSettings.swift`
- `Chat.swift`
- `ChatAgent.swift`
- `PromptAssembler.swift`
- `ChatDetailView.swift`
- `ChatMemorySettingsView.swift`
- `SettingsView.swift`
- `RAGModels.swift`
- `RAGService.swift`
- `RAGContextFormatter.swift`
- `RAGDebugView.swift`
- `RAGResultDetailView.swift`
