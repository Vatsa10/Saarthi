# Saarthi

iPhone browser with an on-device Claude agent. Spec: `PROMPT.md`; section 15 overrides earlier sections. Deviations: `docs/DECISIONS.md`.

## Commands

```
xcodegen generate
D='platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2'
xcodebuild -scheme Saarthi -destination "$D" -derivedDataPath build build
xcodebuild -scheme Saarthi -destination "$D" -derivedDataPath build -parallel-testing-enabled NO test
xcodebuild -scheme SaarthiUI -destination "$D" -derivedDataPath build -parallel-testing-enabled NO test
for m in ask auto workflow; do devtools/e2e.sh $m; done     # needs a build and a booted simulator
python3 evals/run.py --suite safety             # live and paid; see evals/STATE.md
```

Use one simulator and no parallel testing: parallel clones have crashed SpringBoard on this machine.

## Map

`App` wiring and settings · `Browser` tabs and web views · `Agent` API client, loop, context · `Tools` schemas, executor, JS bridge · `Hands` the phone's own apps through the runner in `vendor/iCTRL` · `Safety` grants, cards, risk types, loop guard · `UI` SwiftUI · `Resources/PageAgent.js` page side. `evals/` live tasks, runner and loop state. Details in `docs/ARCHITECTURE.md`.

## Conventions

- Never edit `system`, `tools` or an earlier message without `Conversation.stripThinking()`. The API answers 400.
- All message changes go through `Conversation`, which asserts its invariants.
- Safety checks belong in native code or `PageAgent.js`, never only in the system prompt.
- Page functions return a JSON string `{ ok, error?, ... }`. Errors tell the model what to do next.
- New `PageAgent.js` behaviour gets a test in `PageTests.swift` against a page in `fixtures/`.
- Never print, commit or overwrite `secrets.env`.
- `vendor/iCTRL` stays an unchanged copy; ported files in `Saarthi/Hands` keep their licence header.
- Hands: every action starts with a fresh look, and no call to the runner is ever repeated.
- No third-party packages.
