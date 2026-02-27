# Context Compression

## Что реализовано
- В чате хранится полная история сообщений.
- Для запроса к модели доступно 2 режима:
  - `fullHistory`: отправляется вся история.
  - `compressed`: отправляются summary-блоки + последние `N` сообщений.
- Summary создаются кусками по `K` сообщений и сохраняются в `summaryBlocks` чата.
- Ошибки суммаризации не ломают чат (пропускаются с warning в лог).

## Настройки
`Settings -> Context Compression`
- Enable Compression
- Keep last N
- Summarize chunk size K
- Summary model
- Summary max tokens

## Ручная проверка
1. Создайте чат и отправьте 30+ сообщений.
2. Убедитесь, что после ответов появляются `summaryBlocks` (в логах видны параметры mode/summary blocks).
3. Откройте чат -> `Compare`.
4. Запустите `Run Full vs Compressed`.
5. Сравните 2 результата:
   - input/output/total tokens
   - latency
   - payload messages
   - summary blocks used
6. Проверьте, что в compressed режиме input обычно меньше, а ответы остаются релевантными старому контексту.
