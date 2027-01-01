# Architecture

One iOS app, no server. The only network dependency is `POST /v1/messages`. Hands mode adds a second app on the same iPhone.

```
 UI (SwiftUI) ── AppState ──┬── TabManager ── BrowserTab (WKWebView + delegates)
                            ├── PermissionManager (grants, cards)
                            ├── AgentLoop ── AnthropicClient ── SSEParser ── api.anthropic.com
                            │        ├── Conversation / ContextManager / ChatStore
                            │        └── ToolExecutor ── PageBridge ── PageAgent.js (private world)
                            │                  └── FindTool (inner model call)
                            ├── ToolRouter ── HandsExecutor ── RunnerClient ── 127.0.0.1:8200 (Saarthi Hands)
                            └── Settings (UserDefaults + Keychain)
```

| Folder | Responsibility |
|---|---|
| `App/` | Entry point, wiring (`AppState`), settings, debug launch arguments |
| `Browser/` | Tabs, web view configuration, navigation and dialog delegates |
| `Agent/` | Wire types, streaming client, loop, conversation invariants, context size, persistence |
| `Tools/` | Tool schemas, serial executor, JS bridge, `find` |
| `Safety/` | Site grants, approval cards, risk categories, loop guard |
| `Hands/` | Client of the runner app, element list, app list, screen trust, risk gate, executor, background keep-alive |
| `UI/` | Browser chrome, agent panel, cards, settings |
| `Resources/PageAgent.js` | Accessibility tree, refs, synthetic input, sensitive-field, CAPTCHA and risk checks |

## One step

1. `AgentLoop` looks at the conversation. If the last assistant message has unanswered `tool_use` blocks they run next; otherwise a request goes out. The conversation is the only loop state, so resume after backgrounding is the same code path.
2. `AnthropicClient` streams the reply, retrying transient failures, and returns whole blocks.
3. `ToolExecutor` resolves the tab, asks `PermissionManager` for the site, checks that the host has not changed since the last read, asks about risky targets, acts through `PageBridge`, waits for the page to settle and returns a receipt.
4. `ChatStore` saves. `ContextManager` decides whether to compact or summarise.

## Speed

- Every request carries the whole history, so earlier screenshots go up again each time. A whole screen is packed as JPEG at 0.35, a zoomed part at 0.6, and bodies over 100 kB are sent as gzip. If the server refuses a packed body, the client sends it plain and stays with that.
- The first try of a request gives up after 25 seconds of silence plus time for the upload. After a timeout the connection is closed, so that the next try gets a new one.
- Every action waits for the page by itself. An extra wait ends early once when nothing is loading.
- PDFs are read with PDFKit (`PDFReader`), page by page, as untrusted text like any page.

## Hands

A chat is either Browser or Hands (`Chat.hands`), because tools and system prompt cannot change within a chat. `ToolRouter` picks the executor; the loop, history, notes, todo list, decision layer and cards are shared.

`HandsExecutor` does not trust what it saw earlier. Before every action it asks the runner whether the phone is locked and what is on the screen now, stops the task (`TaskStop`) for a lock, a system alert or an app that is not allowed, finds the chosen control again on the fresh list, applies the refusals, asks about risk, looks once more after an answer, and only then acts. After it, two equal lists in a row count as settled, and the new list goes back with the result.

iOS would suspend the app as soon as Safari comes to the front. `Presence` keeps a microphone session open during a task and throws the sound away. In the simulator it plays silence instead, because opening the Mac's microphone there can end the app.

`RunnerClient` seals each request with a key from pairing (HMAC-SHA256 stream and tag, `Envelope`) and never repeats one.

## Append-only history

Current models tie each thinking block to the exact `system`, `tools` and messages before it. So `system` and `tools` are fixed for a chat, and changing facts (time, tabs, mode) travel in the newest user message. The few deliberate edits (compaction, restore from disk, toggling the JavaScript tool) remove all earlier thinking blocks in the same step.
