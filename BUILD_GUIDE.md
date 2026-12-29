# Saarthi build guide

What you get: one iPhone app. A browser on top, a Claude chat panel underneath. You type a task, Claude reads and operates the page inside the app, asks before entering a new site or doing anything irreversible, and leaves logins, codes, card details and CAPTCHAs to you. Everything runs on the phone; the only thing it talks to is the Anthropic API.

It follows the Claude in Chrome design: agent loop in the client, the same tool set (`read_page`, `find`, `form_input`, `computer`, `navigate`, `get_page_text`, tabs, `update_plan`), per-site permissions and a plan mode. It is your own app on your own API key, not an Anthropic product.

## 1. One-time setup on the Mac

1. Open Xcode once and let it finish installing components. Check the command-line tools:
   ```
   xcode-select -p        # should print a path inside Xcode.app
   xcrun simctl list devices available | head
   python3 --version      # comes with the Xcode command-line tools
   ```
   If the path is wrong: `sudo xcode-select -s /Applications/Xcode.app`.
2. Install XcodeGen: `brew install xcodegen`.
3. Claude Code installed and signed in (`claude --version`).
4. An Anthropic API key from the Claude Console. API usage is billed per token, separately from a Claude subscription.

## 2. Prepare the project folder

```
mkdir -p ~/code/Saarthi
cd ~/code/Saarthi
```

1. Save `PROMPT.md` into this folder.
2. Optional but recommended, so the build can run its one live test. Create `secrets.env` with an editor (keeps the key out of shell history):
   ```
   nano secrets.env
   ```
   One line:
   ```
   ANTHROPIC_API_KEY=sk-ant-...
   ```
   Do not `export ANTHROPIC_API_KEY` in the shell you start Claude Code from, or Claude Code may bill the build itself to that key.
3. Optional, fewer permission prompts during the build. Create `.claude/settings.json`:
   ```json
   {
     "permissions": {
       "allow": [
         "Bash(xcodegen *)", "Bash(xcodebuild *)", "Bash(xcrun *)",
         "Bash(python3 *)", "Bash(git *)", "Bash(brew install xcodegen)"
       ]
     }
   }
   ```

## 3. Run the build

```
cd ~/code/Saarthi
claude
```

Pick your strongest model with `/model`, then send:

```
Read PROMPT.md and build everything it specifies. Work through every gate in section 13 without stopping, and finish with the final report from section 14.
```

- Expect a long session. The prompt makes it build, run unit tests in the Simulator, run a scripted end-to-end pass against a mock API, and fix failures before moving on.
- If it stops early: `Continue from the first failing gate in PROMPT.md section 13.`
- If the context fills up, start a new session in the same folder with the same instruction. The repo, `docs/DECISIONS.md` and git history carry the state.
- Gate G4 is the only step that spends API credit during the build (one short task).

## 4. Try it in the Simulator

```
cd ~/code/Saarthi
open Saarthi.xcodeproj      # choose an iPhone simulator, press Run
```

Open Settings in the app, paste your API key, then type a task, for example: `Open news.ycombinator.com and tell me the top three stories.`

## 5. Install on your iPhone

1. On the iPhone: Settings > Privacy & Security > Developer Mode > on, then restart. Connect by cable and tap Trust.
2. In Xcode: Settings > Accounts > add your Apple ID.
3. Set signing in `project.yml` so regenerating the project keeps it:
   - `PRODUCT_BUNDLE_IDENTIFIER`: something unique, for example `in.yourdomain.Saarthi`
   - `DEVELOPMENT_TEAM`: your team ID (Xcode shows it under Signing & Capabilities after you pick a team once)

   Then `xcodegen generate` and reopen the project.
4. Select your iPhone as the run destination and press Run.
5. First launch only: Settings > General > VPN & Device Management > trust your developer certificate.
6. In the app: Settings > paste the API key. Copy it on the Mac and paste on the phone with Universal Clipboard, or AirDrop a note.

After that the Mac is not needed. The app works anywhere the phone has internet.

A free Apple ID signs the app for 7 days; re-run from Xcode to renew. A paid developer account gives one year.

## 6. Using it

- **Modes.** "Ask before acting" prompts the first time the agent touches each site. "Follow a plan" has the agent propose the sites and steps first; approving the plan covers those sites for that chat.
- **Logins.** Sign in to each site once inside the app; sessions persist. When a task hits a login, a code or a CAPTCHA, the agent stops and asks you. Do it on the page, then tell it to continue.
- **Approvals.** Buy, send, delete and account-change buttons ask every time, even on sites you always allow.
- **Stop.** The stop button ends the current run immediately.
- **New chat** when you switch tasks. Long chats cost more per step.

## 7. What to expect

- **Scope.** It automates websites inside this app. iOS does not let any app control Safari, Chrome or other apps.
- **Foreground.** iOS suspends the app in the background. A running task pauses and resumes when you come back.
- **Blind spots.** The agent cannot see inside cross-origin iframes (many embedded payment and login widgets). Canvas-heavy apps rely on screenshots and are less reliable.
- **Bot detection.** Some sites block automated behaviour.
- **Cost.** Each step sends the page tree to the model; screenshots cost more. Prompt caching is on. The model is selectable in Settings.
- **Safety gap versus the real thing.** Anthropic's extension has server-side classifiers and site categorisation. This app has only its local rules: per-site permission, sensitive-field refusal, risky-click approval. Keep the JavaScript tool off unless you need it, and do not leave it running on banking sites.
- **Key on device.** The API key sits in the iPhone Keychain. That is fine for personal use. To give the app to anyone else, put a small proxy in front of the API instead of shipping a key.

## 8. Troubleshooting

| Symptom | Fix |
|---|---|
| `xcodebuild` cannot find a simulator | `xcrun simctl list devices available`, use a name from that list; install a runtime in Xcode > Settings > Components. |
| "API key rejected" | Re-paste the key in Settings; check it is active in the Console and has credit. |
| Replies stop with a rate-limit or overloaded message | The app retries a few times. Wait a minute, or pick a different model. |
| Google sign-in says the browser is not secure | Confirm the Safari user-agent setting from the prompt is in place; otherwise sign in with email and password on the site itself. |
| Agent says "stale ref" repeatedly | The page re-renders heavily. Tell it to read the page again, or do that step yourself. |
| Agent cannot click something you can see | Probably inside a cross-origin iframe or a canvas. Do that step yourself and tell it to continue. |
| Chat gets slow or expensive | Start a new chat. |
| App stops opening after a week | Free signing expired. Run again from Xcode. |
