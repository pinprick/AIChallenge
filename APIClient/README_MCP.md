# MCP Integration

This document describes how Model Context Protocol (MCP) is currently integrated into the iOS app.

## Overview

The app has a built-in MCP client layer that can:

- connect to one or more MCP servers over HTTP-based transports
- discover remote tools
- build a unified in-app tool registry
- route tool calls from the agent to the correct server
- expose MCP state and tools through debug UI

The MCP integration is used in two main ways:

- by the main chat agent for tool calling during LLM runs
- by the standalone pipeline demo / example tool workflows

## Main Components

- `MCPModels.swift`
  JSON-RPC and raw JSON helper models.
- `MCPService.swift`
  Low-level MCP transport client.
- `MCPOrchestration.swift`
  Multi-server orchestration, session lifecycle, registry building, and debug view model.
- `MCPDebugViews.swift`
  Debug UI for server connections, unified registry, and execution traces.
- `PipelineToolService.swift`
  Thin tool wrapper for the pipeline demo flow.

## Configuration

MCP server configuration is stored in `AppSettings` as an array of `MCPServerConfig`.

Each server config contains:

- `name`
- `endpoint`
- `transportType`
- `isEnabled`

Current transport enum:

- `sse`
- `streamableHTTP`
- `stdioBridge`

In the current build:

- `sse` is supported
- `streamableHTTP` is supported
- `stdioBridge` is declared but not implemented

Settings entry points:

- `Settings` tab
- `MCP` section
- `MCP Servers`
- `Unified Tool Registry`

There are also quick entries for:

- `MCP Weather Tool`
- `MCP Pipeline Demo`

## Low-Level MCP Client

`MCPService` is the low-level transport implementation.

It currently supports:

1. `initialize`
2. `notifications/initialized`
3. `tools/list`
4. `tools/call`

The service:

- uses `URLSession`
- sends JSON-RPC payloads over HTTP
- supports standard JSON responses
- supports `text/event-stream` responses by extracting `data:` lines
- stores and reuses `Mcp-Session-Id` per endpoint

Important methods:

- `connectAndLoadTools(endpoint:)`
- `callTool(endpoint:name:arguments:)`

## Orchestration Layer

`MCPOrchestrator` is the app-level MCP router.

It is responsible for:

- reading configured servers from `AppSettings`
- maintaining one `MCPServerSession` per server
- connecting only enabled servers
- caching each server’s discovered tools
- building a unified `MCPToolRegistry`
- routing tool calls by public tool name

### MCPServerSession

Each session tracks:

- current `MCPServerConfig`
- connection state
- cached tools
- session ID
- last error

Connection states:

- `disconnected`
- `connecting`
- `connected`
- `failed`
- `disabled`

### Unified Tool Registry

The app merges tools from all connected servers into one public registry.

If tool names are unique across servers:

- the public tool name stays simple

If tool names collide:

- the registry prefixes the name with a sanitized server name

This allows the agent to call a single public tool namespace without manually choosing a server first.

## Agent Integration

The main chat agent uses the orchestrator through:

- `mcpOrchestrator.availableTools()`
- `mcpOrchestrator.executeTool(namedPublicName:arguments:)`

High-level flow:

1. The agent asks the orchestrator for available MCP tools.
2. Tool definitions are exposed to the model.
3. If the model emits tool calls, the agent parses them.
4. The orchestrator resolves the public tool name to a concrete server + original remote tool name.
5. The tool is executed on the target server.
6. Tool output is sent back into the model loop.
7. Execution details are stored in `AgentRunTrace`.

This means MCP tool use is part of the main agent loop, not a separate side system.

## Execution Tracing

When the agent uses MCP tools, the app records execution trace steps including:

- tool name
- routed server
- argument summary
- result summary
- status
- duration

These traces are visible in the chat UI through:

- chat screen
- `Trace`

Debug trace UI lives in:

- `MCPDebugViews.swift`

## Debug UI

### 1. MCP Servers

`MCPServersView` shows configured servers and lets you:

- add a server
- edit server name
- edit endpoint
- change transport type
- enable / disable the server
- refresh connections

Per-server debug info includes:

- connection state
- tool count
- session ID

### 2. Unified Tool Registry

`MCPToolRegistryView` shows the merged public registry grouped by server.

For each tool it can show:

- public tool name
- original remote tool name
- description
- compact schema summary

### 3. Execution Trace

`ExecutionTraceListView` and `ExecutionTraceDetailView` show:

- run status
- total duration
- tool steps
- per-step routed server and results

## Pipeline Demo Integration

`PipelineToolService` is a smaller MCP wrapper used for the pipeline demo flow.

It assumes a canonical set of tools exists on the target server:

- `search`
- `summarize`
- `save_to_file`

The service:

- loads tools from the MCP server
- resolves actual remote tool names
- caches those names per endpoint
- calls the tools with typed arguments
- decodes typed tool responses

This layer is separate from the orchestrator-driven chat agent flow, but it still uses the same `MCPService` transport.

## Error Handling

### MCPServiceError

Low-level transport and protocol errors include:

- invalid endpoint URL
- invalid HTTP response
- missing response data
- missing SSE `data:` line
- JSON-RPC error returned by the server

### MCPOrchestratorError

App-level routing errors include:

- unsupported transport
- tool not found in unified registry
- session unavailable for the selected server

Current behavior:

- disabled servers are skipped cleanly
- failed servers do not prevent other servers from being used
- refresh failures are recorded in per-server snapshot state
- the registry is built only from successfully connected servers

## Current Transport Notes

The code defines multiple transport types, but current practical support is limited:

- `streamableHTTP`: supported
- `sse`: supported through event-stream parsing
- `stdioBridge`: not implemented in this build

If `stdioBridge` is selected, the app surfaces an explicit unsupported transport error.

## How To Inspect MCP In The App

### Check server configuration

Open:

- `Settings`
- `MCP`
- `MCP Servers`

### Check discovered tools

Open:

- `Settings`
- `MCP`
- `Unified Tool Registry`

### Refresh all configured MCP servers

Open:

- `Settings`
- `MCP`
- `Refresh All MCP Servers`

### Inspect tool usage in a chat run

Open a chat and use:

- `Trace`

## Relationship To The Main Agent

MCP is not just a debug feature.

It is part of the main agent execution path:

- the LLM can see tool definitions
- the LLM can call tools
- calls are routed through the orchestrator
- results are fed back into the model loop

This is why the integration is careful to preserve:

- per-server sessions
- unified public tool names
- detailed execution traces

## Current Limitations

- `stdioBridge` transport is not implemented yet
- the pipeline demo expects a specific canonical tool set
- server-side authentication / advanced transport variants are not modeled here
- the app relies on the remote MCP server to expose valid schemas and JSON-RPC responses

## Files Related To MCP

- `AppSettings.swift`
- `MCPModels.swift`
- `MCPService.swift`
- `MCPOrchestration.swift`
- `MCPDebugViews.swift`
- `PipelineToolService.swift`
- `PipelineDemoView.swift`
- `ChatAgent.swift`
