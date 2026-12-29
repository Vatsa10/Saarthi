# Decisions

## Where the API documentation overrides the prompt

Checked on 2026-12-29 against the Messages API documentation.

| Prompt | What the API does | What we do |
|---|---|---|
| 5.6: rebuild the system prompt for each user message | Current models always think, and tie each thinking block to the exact `system`, `tools` and earlier messages. On `claude-sonnet-5-6` and `claude-opus-5-6` a change before a replayed block is a 400. | The system prompt is fixed for a chat. Time, device, viewport, mode and tabs travel in a `<system-reminder>` text block at the start of each user message. This also keeps the prompt cache warm. |
| 5.2: ignore unknown block types | Thinking blocks must be sent back unchanged, even when their text is empty | Thinking and unknown blocks are stored as received and returned. Only unknown *delta* types are ignored. |
| 5.4: stub old tool results | That edits history, so later thinking becomes invalid | Compaction, restoring a saved chat that had images, and toggling the JavaScript tool remove all earlier thinking blocks in the same step, which the API allows. If the API still reports a mismatch, thinking is dropped and the request retried once. |
| 6: `find` with `max_tokens` 1024 | Haiku 5.5 thinks by default, within `max_tokens` | `thinking: {"type": "disabled"}` on that request, so the 1024 tokens go to the answer. |

## Behaviour

- **Summary request.** A flat text transcript in one user message, without tool definitions. A tool-less request that contained `tool_use` blocks would not be valid. The user's own messages are kept word for word across summaries, not only the first one, because "continue" alone is not a task.
- **Compaction trigger.** After a compaction, the next response only measures the new size. Another pass needs 40,000 more tokens, so a large baseline does not compact on every step.
- **Token count and budget.** All tokens: input, cache writes, cache reads, output, including `find` and summaries. Cached reads cost about a tenth of normal input, so the count overstates cost.
- **Tabs.** The tab on screen when a message is sent joins the agent's tabs and becomes its active tab. The prompt fixed this at the start of the chat, which would break "summarise this page" from a second tab. When a tool runs, the app brings the agent's tab to the front so the user sees what it does.
- **User navigation.** Found by comparing tab URLs before each tool call with those after the previous one. The app cannot tell a user's tap from a late redirect, so the reminder says "changed by the user or the site".
- **Risk checks run inside the click.** The page script refuses a risky click unless it carries the approval for that exact name and category. A page that swaps the button while the card is open triggers a second card.
- **More than the prompt asked of the risk rules.** They also cover ticking a checkbox such as "I agree", and Enter in a message, reply or comment box that has no form.
- **More than the prompt asked of sensitive fields.** Labels such as "Card number" or "Security code" count, and a password field stays secret after a "show password" toggle.
- **JavaScript in Auto.** Still shows its code card unless the site was set to always. Auto lifts site cards only, and a script could get around the other checks.
- **Plans in Ask mode.** `update_plan` shows the plan card there too, and approval grants the sites. In Auto it returns `approved` without a card.
- **`wait` repeated six times in a row** trips the loop guard like any other call.
- **Debug key handling.** With `-apiBaseURL`, the app always sends `test-key`. The prompt preferred the Keychain key; that would send a real key to another server.
- **e2e runs.** `127.0.0.1` is auto-approved except in Auto, where nothing needs approval. `e2e-result.json` also reports `mode` and `cardsShown`.
- **`Saarthi.xcodeproj` is not committed.** `xcodegen generate` creates it.
- **Portrait only, iPhone only.** The panel layout has no landscape design.
