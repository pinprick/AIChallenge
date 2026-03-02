# Context Strategies (No Summary)

This app supports three context strategies for agent requests:

1. `slidingWindow`
2. `facts` (key-value sticky memory)
3. `branching` (tree history with branch switching)

## Settings

Open **Settings** → **Context Strategy**:

- Strategy: Sliding Window / Sticky Facts / Branching
- Window N: 6...30

## In Chat

Open a chat and use toolbar links:

- **Facts**: inspect key-value memory and `updatedAt`
- **Branches**: create checkpoint, create branch from checkpoint, switch branch
- **Strategies**: run 12-step benchmark for all 3 strategies

## What is sent to model

Before each request, logs print:

- strategy kind
- window N
- branch/checkpoint info
- facts count
- full `prompt_before_send` payload JSON

## Manual verification

1. Create chat and send 10-15 messages.
2. Switch strategy to **Sliding Window** and send one more message.
3. Check log line `🧠 Context strategy=slidingWindow ...` and verify only last `N` messages are in `prompt_before_send`.
4. Switch strategy to **Sticky Facts**, send several preference/constraint prompts.
5. Open **Facts** screen and verify key-value records are present and updated.
6. Switch strategy to **Branching**, open **Branches**, create checkpoint and new branch.
7. Continue chat in new branch, then switch back; verify branch-specific continuation.
8. Open **Strategies** and run benchmark. Compare:
   - total input/output tokens
   - total cost
   - step 10/12 final responses

