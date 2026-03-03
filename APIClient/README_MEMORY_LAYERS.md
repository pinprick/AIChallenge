# Memory Layers (Session / Working / Long-term)

## Tabs

- **Projects**: projects, project-level working memory, chats inside project
- **Chats**: all chats
- **Memory**: user long-term memory (Profile / Facts / Policies)
- **Settings**

## Modes

Working Memory mode:
- Off
- Summary only
- Full

Long-term mode:
- Off
- Profile only
- Full

Project sets defaults. Chat can override in **Chat -> Memory**.

## Explicit save actions

In chat message context menu:
- **Save to Working Memory**
- **Save to Long-term Memory**

No automatic memory writes are performed.

## Prompt assembly order

`PromptAssembler` builds request sections in order:
1. System base instructions
2. Long-term memory (mode-dependent)
3. Working memory (mode-dependent)
4. Session history
5. Current user message

Prompt Inspector shows:
- sections
- contribution of WM/LT/History
- token estimate per section (approximate, chars/4)

## Manual test checklist

1. Create a project in **Projects**.
2. Open project and create chat in project.
3. Open **Working memory**, edit Summary + Structured.
4. Open **Memory** tab, edit Profile/Facts/Policies.
5. Open created chat:
   - set chat memory overrides in **Memory**
   - use message context menu to save snippets to WM/LT
6. Open **Inspector** in chat and verify sections change when WM/LT modes are changed.
7. Restart app and verify Projects/WM/LT data persisted.

