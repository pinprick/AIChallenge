# RAG Integration

This document describes how Retrieval-Augmented Generation (RAG) is integrated into the iOS app, how local versus cloud generation works, and how to run the local Python RAG server.

## Overview

The app integrates with a local FastAPI RAG server in the sibling `rag/` project. The server owns:

- document loading
- chunking
- embeddings
- FAISS index storage
- retrieval
- retrieval and retrieval debug

The iOS app does not build embeddings or indexes locally. It calls the server, decodes the response, and uses retrieved chunks to enrich the LLM prompt when RAG is enabled for a chat. Generation is then selected inside the app:

- local retrieval + cloud generation
- local retrieval + local generation

The current grounded response contract from `POST /search` includes:

```json
{
  "answer": "string",
  "sources": [
    {
      "source": "string",
      "section": "string",
      "chunk_id": "string"
    }
  ],
  "quotes": [
    {
      "chunk_id": "string",
      "text": "string"
    }
  ],
  "is_insufficient_context": false,
  "results": [
    {
      "text": "string",
      "score": 0.91,
      "source": "string",
      "title": "string",
      "section": "string",
      "chunk_id": "string",
      "strategy": "structured"
    }
  ]
}
```

For backward compatibility, the app still supports older payloads that only return `results`.

## Server Endpoints

The app currently integrates with these server endpoints:

- `GET /health`
- `POST /build-index`
- `GET /compare`
- `POST /search`
- `POST /compare-retrieval`
- `GET /search-examples`

## Running The RAG Server With `uv`

From the workspace root:

```bash
cd /Users/pinprick/Documents/projects/AIChallenge/rag
uv venv
uv pip install -r requirements.txt
uv run uvicorn app.main:app --reload --port 8001
```

If you prefer to activate the virtual environment:

```bash
cd /Users/pinprick/Documents/projects/AIChallenge/rag
uv venv
source .venv/bin/activate
uv pip install -r requirements.txt
uv run uvicorn app.main:app --reload --port 8001
```

## Local Models

For fully local RAG you need a local embeddings model for the RAG server and a local generation model exposed over HTTP.

Recommended local setup:

- embeddings model: `nomic-embed-text`
- generation model: `llama3.2:3b`

Install them with:

```bash
ollama pull nomic-embed-text
ollama pull llama3.2:3b
```

Start the local inference server:

```bash
ollama serve
```

## First-Time Setup

Generate sample files if needed:

```bash
cd /Users/pinprick/Documents/projects/AIChallenge/rag
uv run python scripts/sample_data.py
```

Build an index:

```bash
curl -X POST http://localhost:8001/build-index \
  -H "Content-Type: application/json" \
  -d '{"strategy":"structured"}'
```

Check the server:

```bash
curl http://localhost:8001/health
curl http://localhost:8001/search-examples
```

## Search Behavior

`POST /search` now does more than raw retrieval.

Server flow:

1. retrieve candidate chunks with metadata
2. apply query rewrite and relevance filtering if enabled
3. compare the best score with `grounded_answer_threshold`
4. if score is too low, return the insufficient-context response
5. otherwise, ask the local generation model for a strict grounded JSON answer
6. validate that:
   - every `chunk_id` exists in retrieved chunks
   - every quote is an exact substring of the matching chunk text
   - grounded answers have sources and quotes unless context is insufficient

If the best retrieval score is below the threshold, the server returns:

```json
{
  "answer": "I don't know based on the available context. Please уточните вопрос.",
  "sources": [],
  "quotes": [],
  "is_insufficient_context": true
}
```

## Example Request

```bash
curl -X POST http://localhost:8001/search \
  -H "Content-Type: application/json" \
  -d '{
    "query": "What is structured chunking?",
    "top_k": 5,
    "strategy": "structured",
    "debug": true
  }'
```

## Main iOS Components

- `RAGModels.swift`
  Typed DTOs for the RAG API, including grounded answer fields.
- `RAGService.swift`
  URLSession-based async client for the RAG server.
- `RAGContextFormatter.swift`
  Formats retrieved chunks into a bounded prompt section for chat requests.
- `RAGDebugView.swift`
  Manual debug UI for health, indexing, retrieval, grounded answers, and example queries.
- `RAGResultDetailView.swift`
  Detail screen for an individual retrieved chunk.

## Configuration

Global RAG configuration is stored in `AppSettings`:

- `ragBaseURL`
- `ragDefaultTopK`
- `ragDefaultStrategy`
- `ragTopKBeforeFilter`
- `ragTopKAfterFilter`
- `ragSimilarityThreshold`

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
- `lastRAGDebugSnapshot: ChatRAGDebugSnapshot?`
- `ragSettings.generationBackend`
- `ragComparisonRuns: [RAGComparisonRun]`

The toggle lives in:

- chat screen
- toolbar button `Memory`
- section `Knowledge Base`
- toggle `Use RAG`

When enabled, the chat screen shows:

- a small `RAG enabled` badge
- the active generation label (`Cloud Gen` or `Fully Local`)
- the latest grounded answer card
- grounded sources
- collapsible grounded quotes
- insufficient-context messaging when applicable

The generation backend switch lives in:

- chat screen
- toolbar button `Memory`
- section `Knowledge Base`
- picker `Generation Backend`

## Prompt Integration

RAG is integrated into the existing prompt assembly flow without replacing the current architecture.

Current chat flow:

1. user enters a message in the chat UI
2. `ChatAgent.send(...)` starts the normal agent pipeline
3. if `chat.isRAGEnabled == true`, the agent calls `RAGService.search(...)`
4. retrieved `results` are passed through `RAGContextFormatter`
5. the formatter builds a separate prompt block from retrieved chunks
6. `PromptAssembler` inserts that block as `Knowledge Base Context`
7. `ChatRAGSettings.generationBackend` selects the generation client:
   - `cloud` uses the existing OpenAI flow
   - `local` uses `LocalLLMClient` through the shared `LLMClient` abstraction
8. grounded answer fields plus generation metadata are stored in `lastRAGDebugSnapshot`
9. the rest of the prompt pipeline stays unchanged

The app does not directly inject `answer`, `sources`, or `quotes` into the model output path. Those fields are used for inspection, grounding visibility, and debug UX.

## Prompt Size Control

RAG context is intentionally bounded before it reaches the model:

- uses at most `ragDefaultTopK` results
- truncates each chunk to a limited number of characters
- caps the total formatted context size

This logic lives in:

- `RAGContextFormatter.swift`

## Fully Local Mode

To run the app without cloud generation:

1. start the local RAG server on `http://127.0.0.1:8001`
2. start the local LLM server on `http://127.0.0.1:11434`
3. in `Settings`, configure the `Custom HTTP` provider:
   - base URL: `http://127.0.0.1:11434`
   - model: `llama3.2:3b` or another locally served model
4. open a chat and go to `Memory`
5. enable `Use RAG`
6. select `Generation Backend -> Local Generation`

In this mode:

- retrieval remains local
- generation remains local
- cloud credentials are not required
- cloud failures do not affect the fully local flow

## Compare Local vs Cloud

The existing chat `Compare` screen now includes `Run Local vs Cloud RAG`.

Each run:

1. performs retrieval once
2. reuses the same retrieved context for both generations
3. executes:
   - local retrieval + local generation
   - local retrieval + cloud generation
4. stores:
   - both answers
   - retrieval latency
   - generation latency
   - total pipeline latency
   - success or failure
   - error summary
   - optional manual preferred answer and notes

## Error Handling

RAG failures should not break the normal chat flow.

Current behavior:

- invalid base URL -> `RAGServiceError.invalidBaseURL`
- empty search query -> `RAGServiceError.emptyQuery`
- non-200 response -> `RAGServiceError.serverError`
- timeout / transport failure -> `RAGServiceError.transport`
- decode failure -> `RAGServiceError.decodingFailed`
- local generation timeout / connection / decode issues -> surfaced as readable `OpenAIClientError.apiError`
- missing cloud API key only breaks the cloud branch; it does not block fully local mode

In the chat pipeline:

- RAG search errors are logged when verbose logging is enabled
- the app continues without RAG context
- the LLM request still goes through

In the grounded response path:

- the client accepts grounded fields when present
- the client still decodes old `results`-only responses
- the client performs lightweight validation for debug display

## Current Limitations

- local HTTP generation does not support tool-calling in the current implementation
- remote token counting is not available for local HTTP providers
- local grounded-answer synthesis falls back to plain JSON prompting when strict structured output is unavailable
- answer quality comparison is manual in the UI rather than an automatic AI judge

## Debug Screen Structure

`RAGDebugView` is organized into these sections:

1. `Service Configuration`
2. `Health`
3. `Build Index`
4. `Compare Chunking Strategies`
5. `Example Queries`
6. `Search`
7. `Search Debug`
8. `Grounded Answer`
9. `Retrieved Chunks`
10. `Compare Retrieval Modes`

The screen is intended for manual testing of:

- service reachability
- indexing
- strategy comparison
- retrieval quality
- grounded answer quality
- insufficient-context fallback behavior
- quote and source validation

## Inspector Support

The prompt inspector and RAG debug inspector now show:

- retrieval query / rewritten query
- result count
- grounded answer text
- sources with `chunk_id`
- quotes with `chunk_id`
- insufficient-context flag
- client-side grounding validation issues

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
- `PromptAssemblyInspectorView.swift`
