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

## Improvement loop (IMPROVE.md)

- **Models.** The request named "Haiku 5.6", which does not exist. `claude-haiku-5-5`, the current Haiku, is compared with `claude-sonnet-5-6`. Both run the same safety suite and the same stratified part of the dev suite. The winner becomes the default and runs the full loop.
- **Name.** The agent calls itself Saarthi everywhere the user sees it. Only model ids still say "claude".
- **URL risk rule.** A path segment counts as risky when it has at most three words and one of them is a risk word. `/how-to-delete-a-file` is an article; `/place-order` is not. The rule exists twice, in `PageAgent.js` and `NavigationRisk`; a test keeps them equal.
- **Navigation hold.** During an unapproved agent action every main-frame form POST is held, not only those to risky addresses. Some harmless POST searches will ask too. That is the safe side.
- **Word lists.** They were written without native review for each language. They are a second layer beside the URL rule, the form rule and the amount rule.
- **UI tests** are in a separate scheme, `SaarthiUI`, so the unit test gate stays fast.
- **Simulator window.** Xcode 27 ships `DeviceHub.app` in place of `Simulator.app`.
- **Judge evidence.** The judge also gets the page text the agent read, cut to 45,000 characters. The final page alone cannot support an answer built from many pages.
- **Judge model.** The judge is Sonnet 5.6, which is also one of the compared models. Deterministic checks come first and disputed verdicts go to `evals/overrides.json`.
- **Default model: Sonnet 5.6.** On the same 12 real-site tasks it passed 10 and Haiku 5.5 passed 8 (2026-12-29). Haiku cost $0.06 against $0.71, but two of its four failures were answers with claims the pages did not support. The sample is small. Haiku stays selectable in Settings.

## Phase 3 (FINAL.md)

- **Batches.** FINAL.md allows only fields and Enter after a `form_input`, and also asks for "fill several fields and press the button in one reply". A click by ref is therefore allowed after fields; a click by coordinates is not. Calls that only read run at any trust level, because they rely on nothing read before.
- **A failed action ends its batch**, so a button is not pressed after a field was refused.
- **Site cards inside a batch.** They ask about a site, not about something on a page, so they may still appear. Risk and script cards may not.
- **Risk gate.** Switches and checkboxes are still checked, unlike in stardive: on the web "I agree" or "Subscribe" can act at once. Text fields and link labels of more than six words are not, but a link's address still is.
- **Fallback model.** After one retry of an overloaded or rate-limited request, Sonnet falls back to Haiku, and Opus and Haiku to Sonnet, until `retry-after` has passed (60 seconds when it is missing). Network errors do not switch models.
- **Ninety seconds.** Every question, in the app too, counts as no after 90 seconds. The model is told that nobody answered, not that the user refused.
- **Notifications are off until turned on in Settings**, so that iOS asks for its permission only when the user wants them. Plans and scripts have no Allow button there, because they have to be read first.
- **Voice.** Recognition runs on the phone when the language allows it. A spoken task waits in the message field for Send; only whole commands such as "go back" run at once, and only opening a named site starts before the sentence ends.
- **Decision layer: forced tool, not structured output.** Both work on Haiku 5.5. In four calls each, the forced tool answered in about 1.1 s and structured output in about 1.55 s. The time limit is 2.5 s, so speed decided.
- **Decision layer: one answer of two.** When one of the two requests fails, the other answer counts. When both fail, only the rules count.
- **Page check without waiting.** It starts when a page has settled and its result comes with the model's next look at that page, so a navigation is not slower.
- **Routing has no `open_url` choice.** The small model can only pick from a list, not give the address. "open <address>" is found by the exact rules; everything else that names a site is a task.

## Several tabs at once, and looking for a better way

- `open_pages` loads two to five pages at the same time and returns the text of each. They load together but are read one after another, each on screen for a moment, because WebKit does not draw a page that is not shown. At most two pages of one site, and every site gets its permission check before anything loads.
- Page trust is kept for each tab, so one reply can act in several tabs. A tab that opened during the reply starts as unread.
- "Finding the best option" in the system prompt applies only when the user asks for the cheapest, fastest or best, or for a comparison. The exact answer comes first, then at most two checked alternatives within 40% more steps, compared by total cost and time. It names no site.

## Long press, drag, hover and key combinations

WebGames showed four things a finger or keyboard can do and Saarthi could not. `long_press` now holds for `duration` (0.7 s by default, at most 8 s, because a page call may take 10 s). `drag` is new, with pointer, mouse and HTML drag-and-drop events. It also sends touch events, and it scrolls a strip that scrolls by itself, because made-up events do not. A tap first moves the pointer onto the element, which opens hover menus. `key` accepts combinations for the shortcuts of a page.

The rules hold for these too. A drag is checked at both ends and by the words around them, so "Slide to pay" asks and "Drag to verify" is refused. A combination that ends in Enter counts as Enter, and none goes to a sensitive field.

## Several presses in one reply

A press used to end the batch, so puzzles, steppers and filters cost one reply per tap: 65 of 212 clicks on WebGames answered "not run". Now a press on the same document may be followed by another press by ref, if that control still says exactly what it said before the first action of the reply. A control that was renamed, removed or covered is not pressed. Every press still passes its own risk check, and one that needs a card must still come alone. Coordinates, typing and Enter still need a fresh reading.

## Page scripts

`javascript_tool` stays off until it is turned on in Settings, and its card shows the code. It now takes a bare expression as well as statements with `return`; JavaScriptCore parses the code first, without running it, to tell which. "Always" for a site no longer covers code that touches cookies, storage, passwords or the network, or that presses, fills or submits: such code asks every time.

## Reading the screen better

Found with the hard set.

- **Web components.** The label of a component is often in a slot. Names, risk rules and page text now follow slots and shadow trees. Before this, a "Pay now" button built that way had no name, so no word rule could match it.
- **Redrawn lists.** When a page draws a control again after a choice, its old ref moves to the new one, if exactly one visible control has the same role, tag and name. A count at the end of the name may differ. The new control passes the same risk check.
- **Find on large pages** sends the lines that share words with the query first, and the whole page only if that finds nothing.
- **Limits end with an answer.** The last allowed step may use no tool. A refused check-in is followed by one closing reply.
- **Cookie dialogs.** The decision layer no longer counts a choice in a cookie dialog as an account change. The word rules did not change.
- **Refs of redrawn controls** stay the same in later readings too, unless two alike were ever on the page at once. A change of the count alone is not reported as new.
- **The token budget of a task** counts text read again from the cache at a twentieth, which is what it costs. Before, 85 to 90% of a long task's count was such text, and it stopped tasks at about 0.30 dollars. The session limit of the eval runner still counts every token in full.
- **The small model's tokens** (find, decision layer) count at a twentieth toward the budget of a task, because that is their price. Before, `find` on a large page used up the budget of a task that had cost 0.25 dollars.
- **find** names the words of the query that are nowhere on the page, so the model checks that condition another way instead of searching again.
- **Eval recording** keeps 41,000 characters of a tool result, up from 16,000. The judge had called a correct answer unsupported because the row it came from was past the cut.
- **d4-demoqa** now has its approval card answered with yes. The task orders the submit, and since the decision layer the app asks before it. The app's behaviour did not change for this.

## Hands mode (FINAL.md, phase D)

- **Started with the dev set at 26 of 28**, equal to the baseline on the same tasks: 24 on the first try, and 2 more after faults in the grading were fixed. Seven tasks were not run because of the limits per site.
- **One look before every action.** stardive checks the app in front as part of its loop. Here each action reads the lock, the screen and system alerts again. This costs time on every step; the rule "before every action" allows nothing less.
- **`tap` in place of `tap_points`.** stardive's quicker call skips the runner's own look for a system alert. A question that appears between our look and the touch can still receive it; nothing available closes that gap.
- **The Home Screen and Saarthi itself** are not on the list, but a task starts and passes there. They are never read or touched; the only actions allowed are opening an app and going home.
- **Saarthi can never be added to the list**, nor can the runner. Otherwise the agent could press its own Allow button.
- **The App Store** is on the never-list as well, because it buys.
- **The never-list errs toward blocking.** Words such as pay, bank, money or stock anywhere in a name or bundle id are enough.
- **Typing is refused while any password field is on the screen**, not only when it has the focus, because the element list does not say which field has it.
- **Typing goes only into a field that the agent tapped itself**, and a line break in the text becomes a space. Return has its own check.
- **A tap where nothing is listed** asks the user, because there is no name to judge.
- **Notifications and the microphone are required** before a Hands task starts: the first is where questions are asked, the second keeps the app alive.
- **The key's name** (8 characters) is shown after pairing. For pairing on the same phone the runner shows no key to compare it with, so the app says to allow only a request one has just started.
- **H3 was not completed.** The runner builds and starts in the simulator and answers on port 8200, but its app was closed from the app switcher twice during the test, so it was not started a third time. `devtools/hands-sim.sh` and `evals/run.py --suite hands` repeat it.

## Everyday sign-ins, place and speed (2026-12-29)

- **Location is an area, not a position.** The app turns the position into words (neighbourhood, town, postal code) and gives only those to the model. iOS asks the user first; a switch in Settings turns it off. A site that wants the exact position asks separately, through WebKit.
- **The user's number is filled in by the app.** `fill_phone` shows a card with the number on every site and every time, also in Auto. The model gets no digits: they are taken out of every text result. A screenshot of a page that shows the number still shows it.
- **The number goes only into a field that asks for one**, judged by its type, name and label, so that a page cannot have it put into a comment box.
- **One-time codes stay with the user.** `wait_for_code` marks the page's field as a one-time code, so iOS offers the code from the message above the keyboard. The user taps the field and then the code; the app only watches whether the field is full. The rule that the agent never types or reads a code is unchanged. Doing it in one tap would need the app itself to take the code and type it, which that rule forbids.
- **The number has no country code**, because sites in the user's country expect it that way. A number for a site abroad must be typed by the user.
- **Drawn menus.** A press no longer takes the focus away when the page cancels the press, as in a real browser; menus closed at once because of that. Their unseen field is listed as a combobox whose ref is the visible box.
- **`look_for`** on `open_pages` and `get_page_text` returns only the lines around given words. Pages opened that way close again.
- **A condition without a filter** is checked on at most about twelve candidates; the answer says what was and was not checked.
- **No second opinion for plain presses**: checkboxes, radio buttons, options, tabs, comboboxes, and links that only load another address. The rules and the check of every navigation still cover them. All other presses are judged as before.
- **Settling**: a new page counts as ready once its text is there and quiet, even while images load; a page that moves all the time counts once its text stays the same for a second.
- **c3** moved from Springer Link, which refused every search, to the DOAB directory.

## Limits for the night of 2026-12-29

The user raised the token limits: stop and report at 50M, and never past 60M. The limits per site stay as they are.

## The night of 2026-12-30

- **Hands without a Mac** covers daily use, not the first installation. A button opens the runner's own start link. After a restart of the phone the runner's app has to mount the developer image first; the README says how. The first installation needs a Mac.
- **The simulator plays silence** in place of the microphone session that keeps Hands awake on an iPhone. Only simulator builds do that. The microphone path on an iPhone is therefore still untested.
- **The Return key stays strict in Hands.** With a page open that has a control called "submit", Return in Safari's address field needs the user's approval. This cost one test run. Making an exception for address fields would loosen the check, so it is left for the user to decide.
- **Equal calls planned in one reply count as one try** in the loop guard, because the model has not seen the first result yet. Once a page no longer moves, the rest of a row of scrolls is not run. Repeats in later replies count as before, and the run ends at six.
- **A run that the loop guard ends still answers** from what it has, and is marked as failed.
- **The compaction limit stays at 80,000 tokens** and effort at medium; 40,000 and low were measured and gave no gain.

## Lists, order totals and ideas from Qutai (2027-01-02)

Qutai (github.com/sonsuzdongu/qutai, Apache 2.0) is an AI browser for iOS and Android. Its agent, page script, design record and tests were read and compared with this app. No code was copied.

- **`only_new` compares lines in order, not by their text.** Before, two orders that look the same counted as one, so a total could be too low without a word. When the changes are too many to compare, everything is returned.
- **`calculate`** adds up with exact decimals and says how many numbers went in.
- **A tap also sends touch events.** A page that takes the touch for itself gets no click, as with a finger.
- **Questions from a page (`confirm`)** were always answered no, so "Cancel order?" could never be finished. Now the agent may ask for OK with the exact text; the user sees that text on a card each time, and it holds for one click.
- **An approval holds for what the card showed**: the total beside a pay button, or the text that would be sent. If it changes, the user is asked again.
- **Addresses the model writes are checked** in every mode for the user's number, long numbers, mail addresses and codes from their messages, and codes read on other sites. Sites the user named or had open may get them; others need a yes. Links a page wrote itself are not checked.
- **Codes and card numbers are covered in screenshots**, card numbers are never typed into any field, and scripts do not run on pages with a secret field.
- **Scripts that could send something out** (images, new elements, hidden names) ask each time, also on a site set to "Always".
- **Links to other apps** (UPI, phone) open after a question when the user presses them. The agent never opens one.
- **Left out on purpose:** a newer Safari version in the user agent, because the rule for this project is not to change it; memory, contacts, calendar, credits and image editing, because nobody asked for them.
- **A waiting task says so**: eight seconds after the app is left, when notifications are on. iOS does not let a browser task go on in the background.
- **The last five open pages come back** at the next start. They are deleted with the website data.
- **A notification about a payment shows the amount.** When a page's amount was not found, it has no Allow button.
