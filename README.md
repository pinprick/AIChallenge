# APIClient iOS Agent

`APIClient/` — это iOS-приложение-агент на SwiftUI. Оно объединяет чат, локальную и облачную LLM-интеграцию, RAG-контекст и MCP tools.

## Главное в проекте

- UI чата: `APIClient/ChatDetailView.swift`
- Основной агент: `APIClient/ChatAgent.swift`
- Интеграция с RAG: `APIClient/RAGService.swift`
- Grounded RAG answer flow: `APIClient/RAGGroundedAnswerService.swift`
- MCP transport: `APIClient/MCPService.swift`
- MCP orchestration и unified tool registry: `APIClient/MCPOrchestration.swift`

## Как устроен flow

1. Пользователь отправляет сообщение в чате.
2. `ChatDetailView` вызывает `ChatAgent.send(...)`.
3. Если сообщение начинается с `/help`, агент идет в специальный help-flow:
   - делает retrieval по документации проекта через RAG
   - пытается подтянуть project-context через MCP
   - возвращает grounded ответ по устройству проекта
4. Если сообщение начинается с `/review`, агент идет в специальный review-flow:
   - получает branch/diff/changed files через MCP
   - при необходимости читает содержимое изменённых файлов
   - делает retrieval по docs/code через RAG
   - просит LLM вернуть строгий JSON code review
   - рендерит результат в чате и даёт share как markdown
5. Для обычных сообщений агент использует стандартный chat flow.
6. Если выбранный LLM поддерживает tool calling, агент может вызвать MCP tools и в обычном чате, включая `Simple Chat`.

## `/help`

Поддерживаются варианты:

- `/help`
- `/help как устроен проект?`
- `/help где лежит логика RAG?`
- `/help как работает MCP?`

Команда встроена в существующий `ChatAgent`, а не реализована как отдельная параллельная система.

## `/review`

Поддерживаются варианты:

- `/review`
- `/review проверь архитектурные риски`

Команда встроена в существующий `ChatAgent`, а не реализована как отдельная параллельная система.

## Networking / локальные сервисы

Приложение ходит в локальные сервисы по HTTP (RAG и MCP) и может ходить в облачный LLM provider (например, OpenAI) — в зависимости от выбранного провайдера и настроек.

### Диагностика сетевых проблем

- Трассировка выполнения агента (шаги tool calls / финальный ответ / ошибки, включая routed server name): `APIClient/AgentExecutionTrace.swift`
- Логи по LLM-turn’ам, где фиксируются provider и endpoint (удобно проверять, куда реально ушёл запрос): `APIClient/AgentLogFormatter.swift`

## Что нужно для работы

- OpenAI API key для облачной модели, если выбран OpenAI provider
- локально запущенный RAG server на `http://127.0.0.1:8001`
- локально запущенный MCP server на `http://127.0.0.1:8000/mcp`

## Настройки

В приложении проверьте:

- `RAG Base URL`: `http://127.0.0.1:8001`
- `MCP endpoint`: `http://127.0.0.1:8000/mcp`
- transport: `streamableHTTP`
- MCP server enabled: `on`

Если хотите подробнее по внутренним подсистемам, смотрите:

- `APIClient/README_RAG.md`
- `APIClient/README_MCP.md`
- `APIClient/README_LLM_PROVIDERS.md`
- `APIClient/README_CONTEXT_STRATEGIES.md`
