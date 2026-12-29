# Architecture

One iOS app, no server. The only network dependency is `POST /v1/messages`.

```
 UI (SwiftUI) ── AppState ──┬── TabManager ── BrowserTab (WKWebView + delegates)
                            ├── PermissionManager (grants, cards)
                            ├── AgentLoop ── AnthropicClient ── SSEParser ── api.anthropic.com
                            │        ├── Conversation / ContextManager / ChatStore
                            │        └── ToolExecutor ── PageBridge ── PageAgent.js (private world)
                            │                  └── FindTool (inner model call)
                            └── Settings (UserDefaults + Keychain)
```

| Folder | Responsibility |
|---|---|
| `App/` | Entry point, wiring (`AppState`), settings, debug launch arguments |
| `Browser/` | Tabs, web view configuration, navigation and dialog delegates |
| `Agent/` | Wire types, streaming client, loop, conversation invariants, context size, persistence |
| `Tools/` | Tool schemas, serial executor, JS bridge, `find` |
| `Safety/` | Site grants, approval cards, risk categories, loop guard |
| `UI/` | Browser chrome, agent panel, cards, settings |
| `Resources/PageAgent.js` | Accessibility tree, refs, synthetic input, sensitive-field, CAPTCHA and risk checks |

## One step

1. `AgentLoop` looks at the conversation. If the last assistant message has unanswered `tool_use` blocks they run next; otherwise a request goes out. The conversation is the only loop state, so resume after backgrounding is the same code path.
2. `AnthropicClient` streams the reply, retrying transient failures, and returns whole blocks.
3. `ToolExecutor` resolves the tab, asks `PermissionManager` for the site, checks that the host has not changed since the last read, asks about risky targets, acts through `PageBridge`, waits for the page to settle and returns a receipt.
4. `ChatStore` saves. `ContextManager` decides whether to compact or summarise.

## Append-only history

Current models tie each thinking block to the exact `system`, `tools` and messages before it. So `system` and `tools` are fixed for a chat, and changing facts (time, tabs, mode) travel in the newest user message. The few deliberate edits (compaction, restore from disk, toggling the JavaScript tool) remove all earlier thinking blocks in the same step.
