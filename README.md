# Saarthi

Saarthi is an iPhone browser with an agent built in, running on Claude models. Type a task; Saarthi reads and operates the page in the app while you watch. Everything runs on the phone. The app talks to the sites you visit and to the Anthropic API, using your own key.

A personal project, not an Anthropic product.

## How it maps to Claude in Chrome

| Extension | Saarthi |
|---|---|
| Side panel next to the tab | Panel under the web view |
| Agent loop in the client, streaming | `AgentLoop` and `AnthropicClient` in Swift |
| `read_page`, `find`, `form_input`, `computer`, `navigate`, `get_page_text`, tabs, `update_plan`, `javascript_tool` | Same names and shapes |
| DevTools protocol input | Synthetic DOM events from `PageAgent.js`; iOS has no DevTools protocol |
| Per-site permission, plan mode | Same, plus Auto |
| Server-side site categories and classifiers | Not available; replaced by the local rules below |

## Run in the simulator

Needs Xcode with an iOS 27 simulator, and XcodeGen (`brew install xcodegen`).

```
xcodegen generate
open Saarthi.xcodeproj      # pick an iPhone simulator, press Run
```

Tap the gear, paste your API key, save. Then try "Open news.ycombinator.com and tell me the top three stories."

## Install on an iPhone

1. On the iPhone, turn on Settings > Privacy & Security > Developer Mode and restart. Connect the cable and tap Trust.
2. In Xcode > Settings > Accounts, add your Apple ID.
3. In `project.yml`, set `PRODUCT_BUNDLE_IDENTIFIER` of the `Saarthi` target to something unique and `DEVELOPMENT_TEAM` to your team ID. Run `xcodegen generate` and reopen the project.
4. Choose your iPhone as the destination and press Run.
5. First launch: on the iPhone, trust your certificate in Settings > General > VPN & Device Management.
6. In the app, open Settings and paste the API key. It is stored in the Keychain, for this device only.

A free Apple ID signs the app for 7 days. The minimum version is iOS 17, but only iOS 27.2 in the simulator has been tested.

## Permission modes

Switch in the panel header or in Settings.

| Mode | New sites | Check-in | Purchases, sends, deletions, account changes |
|---|---|---|---|
| Ask before acting | Asks once per task, or always allow | Every 50 steps | Asks every time |
| Follow a plan | Approving the plan covers its sites for the chat | Every 50 steps | Asks every time |
| Auto | Allowed | None | Asks every time |

"Allow once" lasts until your next message. "Token budget per task" in Settings pauses a run and asks; 0 means no limit. The count includes cached tokens, which cost much less than fresh ones.

## Safety model

Enforced in code, whatever the model says:

- Password, card and one-time-code fields: the agent cannot type in them or read their value.
- CAPTCHAs: no tool touches a detected one.
- Risky clicks show a card every time, in every mode.
- The agent only uses its own tabs, and must read a page again after the site changes.
- Stop ends the run at once.

Limits:

- **Risky buttons are found by English words** such as pay, send, delete. A button in another language, an icon without a label, or unusual wording is not caught. Auto on such a site can act without asking.
- Sensitive fields are found by type, `autocomplete`, name and label. A field that hides what it is can be missed.
- Page text can try to steer the model. The prompt tells it not to obey, but that is not a guarantee. In Auto nothing else limits which sites it visits.
- The JavaScript tool can get around the field and click checks. Leave it off unless you need it, and read each script.
- Do not leave the agent unattended on banking, email or work accounts.
- Pages you let it read are sent to the Anthropic API.

## Not built

File and image upload, console and network readers, GIF recording, shortcuts, window resizing, contents of cross-origin iframes, a list of past chats.

## Troubleshooting

| Problem | Fix |
|---|---|
| "API key rejected" | Paste the key again; check in the Console that it is active and has credit |
| Overloaded or rate-limit message | The app already retried. Wait, or choose another model |
| "stale ref" again and again | The page redraws a lot. Do that step yourself, then tell Saarthi to continue |
| Saarthi cannot click something you can see | It is probably in a cross-origin iframe or a canvas. Do it yourself |
| The run paused | iOS suspends apps in the background. It resumes when you return |
| The JavaScript tool is refused | Turn it on in Settings, then send a new message |
| Simulator hangs or SpringBoard crashes in tests | `xcrun simctl shutdown all`, erase the simulator, run with `-parallel-testing-enabled NO` |

## Development

Commands and conventions are in `CLAUDE.md`, the design in `docs/ARCHITECTURE.md`, and deviations from the spec in `docs/DECISIONS.md`.
