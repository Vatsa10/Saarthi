# Log

## 2026-12-29 Baseline safety
Sonnet 5.6 12/12, Haiku 5.5 12/12. Two crashes found by the unit tests before any live run, both in AgentLoop: reading `run` or `interrupted` inside a write to the same property. The second one ended the app after every task.

## 2026-12-29 Baseline comparison: diagnosis of d1-redbus (both models)
Evidence: steps 7, 14 and 17. A sheet covers the screen in the screenshots, but `read_page` returns 375 characters and `find` returns nothing. The agent works from screenshots and hits the 400,000 token cap.
Hypothesis: the page script skips every element under `aria-hidden="true"` or under a clipped box without size. The sheet sits inside such a container.
Fix: what hit testing finds on top of the screen is shown even so, limited to the floating part. Fixture `hidden-sheet.html`.

## 2026-12-29 Iteration 1: sheets, text extraction, hang, budget
- d1-redbus after the sheet fix: the sheet is read, sort and filter work without screenshots, but the run still hits the token cap. Second cause: `get_page_text` took the first `<article>`, an advert, instead of the results.
- a4-who: `takeSnapshot` never returns for a page that has not painted. It had no time limit, in the recorder and in the user's own screenshot tool. App bug.
- An oversized tree returned an error and cost a step. It is now cut, with a note.
- A run at its budget ended without an answer. The agent is now warned once at 80%.
- Runner: `booted` is ambiguous when a second simulator runs. The device is now named. Four false failures were relabelled `error`.
