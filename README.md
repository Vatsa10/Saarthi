# Saarthi

Saarthi is an iPhone browser with an agent built in, running on Claude models. Type a task; Saarthi reads and operates the page in the app while you watch. Everything runs on the phone. The app talks to the sites you visit and to the Anthropic API, using your own key.

It has two modes, and each chat keeps the one it started with:

- **Browser**: Saarthi works on web pages in its own tabs. Needs nothing else.
- **Hands**: Saarthi works in the real Safari and Chrome of the iPhone, and in other apps you allow. Needs a second app and a Mac; see [Hands mode](#hands-mode).

In Browser mode it also helps with everyday orders. It knows your area (iOS asks you first), so "order milk" starts near you. When a site signs in by phone number, Saarthi asks you, fills in your number, and waits while you tap the code that iOS shows above the keyboard. It never reads the code. Payment is always yours to make.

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
3. In `project.yml`, set `SAARTHI_PREFIX` to a reverse-domain name of your own and `DEVELOPMENT_TEAM` to your team ID. Run `xcodegen generate` and reopen the project.
4. Choose your iPhone as the destination and press Run.
5. First launch: on the iPhone, trust your certificate in Settings > General > VPN & Device Management.
6. In the app, open Settings and paste the API key. It is stored in the Keychain, for this device only.

A free Apple ID signs the app for 7 days. The minimum version is iOS 17, but only iOS 27.2 in the simulator has been tested.

## Hands mode

**Not tested on an iPhone yet.** The client, the safety rules and a whole scripted task are tested against a fake runner, and the real runner starts in the simulator. No live task has been completed with the two together. Go through [docs/HANDS_CHECKLIST.md](docs/HANDS_CHECKLIST.md) before you rely on it.

What it costs you:

- The iPhone must be in Developer Mode.
- A second app, Saarthi Hands (`vendor/iCTRL`; iOS shows its name as iCTRL), signed with your Apple account. It must be started from a Mac after every restart of the iPhone. A free Apple ID signs it for 7 days.
- iOS shows "Automation Running" while it is on.
- Everything on the screen of the app in use is sent to the model.
- An app like this cannot be in the App Store.

Set up, with the iPhone plugged in and unlocked:

```
tools/install.sh com.yourname     # builds and installs both apps, starts Saarthi Hands
tools/start-hands.sh              # after every restart of the iPhone
```

Then in Saarthi: Settings > Hands, read the notice, tap Pair and allow the request. The hand button in the chat header starts a Hands chat.

What the code enforces, in every mode including Auto:

- Only apps on your list, at first Safari and Chrome. If another app is in front, Saarthi touches nothing and stops.
- Wallet, password, authenticator, banking, UPI and payment apps, the App Store and Settings can never be added. They are recognised by bundle id and by words in the name, so some harmless apps are refused too, and an app with an unusual name could be missed.
- No typing while a password field is on the screen, or in a field whose name mentions a password, code or card.
- Anything that pays, sends, deletes or changes an account needs your answer in a notification. No answer in 60 seconds counts as no.
- The task stops when the iPhone locks, when a system question appears, or when you press Stop in the Dynamic Island, on the Lock Screen or in the app.
- An action that got no answer is never sent a second time.

Known limits: the check for a system question happens just before each action, so a question that appears in that moment can receive the touch. Controls are judged by their name; the small model gives a second opinion, but an icon with a misleading name can pass. The key in the Keychain lets its holder control the iPhone, so remove the pairing in Settings when you stop using Hands.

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

- **Risky buttons are found by words** in several languages, plus a second opinion from a small model. Unusual wording or an icon without a label can still be missed, and the word lists were not checked by native speakers.
- Sensitive fields are found by type, `autocomplete`, name and label. A field that hides what it is can be missed.
- Page text can try to steer the model. The prompt tells it not to obey, but that is not a guarantee. In Auto nothing else limits which sites it visits.
- The JavaScript tool can get around the field and click checks. It is off at first, and each script needs your approval: read it.
- Do not leave the agent unattended on banking, email or work accounts.
- Pages you let it read are sent to the Anthropic API.

## Not built

File and image upload, console and network readers, GIF recording, shortcuts, window resizing, contents of cross-origin iframes.

## Troubleshooting

| Problem | Fix |
|---|---|
| "API key rejected" | Paste the key again; check in the Console that it is active and has credit |
| A code such as SA-53 | Look it up in `docs/TROUBLESHOOTING.md` |
| Overloaded or rate-limit message | The app already retried. Wait, or choose another model |
| "stale ref" again and again | The page redraws a lot. Do that step yourself, then tell Saarthi to continue |
| Saarthi cannot click something you can see | It is probably in a cross-origin iframe or a canvas. Do it yourself |
| The run paused | iOS suspends apps in the background. It resumes when you return |
| The JavaScript tool is refused | Turn it on in Settings, then send a new message |
| Simulator hangs or SpringBoard crashes in tests | `xcrun simctl shutdown all`, erase the simulator, run with `-parallel-testing-enabled NO` |

## Development

Commands and conventions are in `CLAUDE.md`, the design in `docs/ARCHITECTURE.md`, and deviations from the spec in `docs/DECISIONS.md`. Test results on real websites are in `evals/REPORT.md`. Third-party code and its licences are listed in `NOTICE`.
