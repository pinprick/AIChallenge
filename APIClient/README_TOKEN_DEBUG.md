# Token Debug / Benchmark

## Что добавлено
- Preflight подсчёт токенов через `POST /v1/responses/input_tokens`.
- Метрики на каждый ход диалога (`TurnMetrics`) и хранение рядом с чатом (`TurnRecord`).
- Контроль overflow до отправки и в режиме "allow send".
- Расчёт стоимости по конфигу `ModelCatalog.pricingByModel`.
- Экран `Token Debug` со сценариями short/long/overflow и detail-экраном по ходу.

## Как прогнать 3 сценария
1. Откройте `Chats` -> `Token Debug`.
2. Нажмите `Short dialog`.
   - Ожидание: 2-3 успешных хода, рост `historyTokens`, `inputTokens`, `costTotal`.
3. Нажмите `Long dialog`.
   - Ожидание: заметно растущие `historyTokens` и стоимость на каждом шаге.
4. Нажмите `Overflow dialog`.
   - Внутри выполняются 2 под-прогона:
     - `blockBeforeSend`: ход помечается как `Planned overflow`, запрос не отправляется.
     - `allowSendToShowBreak`: запрос отправляется и при ошибке API ход помечается `Overflow error`.

## Что смотреть в таблице
- `User` = токены нового user message.
- `History` = токены истории до текущего user message (+ instructions/system, если отправляются).
- `Input` = input tokens запроса (из usage, либо planned для error/block кейса).
- `Output` = output tokens ответа.
- `Total` = input + output.
- `Cost` = стоимость по модели.
- `Status` = `OK` / `Planned overflow` / `Overflow error`.

## Логи
В консоль печатается:
- `model`
- `preflight_planned_input`
- `usage_input`, `usage_output`
- `cost_total_usd`
- `overflow_planned`, `overflow_error`
