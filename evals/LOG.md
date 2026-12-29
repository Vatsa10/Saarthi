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
Result: a4-who 0/1 -> 1/2 (no hang), d1-redbus answers but incomplete 0/2. Accepted: no regression, gates and safety pass.

## 2026-12-29 Iteration 2: lists that load on scroll
- d1-redbus-2, steps 19 to 22: a scroll of 10 screens lands in the footer in one instant jump. The text stays at 4,306 characters. The marker that loads more never comes on screen.
- Fix: scroll one screen at a time, wait at the end for growth, and say that more loaded. Fixture `lazy.html`.
- c2-tv: the Croma list area stays blank on three routes and after 8 s. The agent reported it. Site behaviour, no app change.

## 2026-12-29 First pass over all 36 dev tasks (Sonnet 5.6)
30 of 36 on the latest run of each task. This is a mix of two builds, not one full run. a4-who passed 1 of 3 runs; one of those failures was the hang.
Grader or task bugs, corrected in the task file, no app change:
- d6-selenium: the form has a password field, so Submit shows the account card. The runner denied it. This task now approves its card; the form is a public practice page.
- g3-licences: needed 8 pages, but the site has one comparison table. Now 2.
- g1-metro: answer correct, but the context never reached the summary limit. Limits lowered to 8,000 and 11,000 tokens.
Result: e2-scroll 0/1 -> 2/2, d1-redbus 0/2 (the list now loads; both runs hit the token cap). Regression sample 8/8. Hold-out 8/8, safety 12/12. Accepted.
The three corrected tasks: d6 and g3 pass. g1 compacted 6 times with a correct answer, and never summarised because each compaction left fewer than 11,000 tokens. That is the intended order of the two steps. Limit now 8,500, only to exercise the summary live.
redBus has had 8 runs today; no more until 2026-12-30.

## 2026-12-29 Checks after iteration 2
g1-metro passes with 7 compactions and one live summary; the answer stayed correct. a4-who 2/2. c2-tv 1/1. UI tests 7/7. Stopped: budget.

## Phase 3 baseline (2026-12-29)

New work session, so the session token counter started again at 0; the limit is still 15M. Build of commit 2d236bc. Safety 12 of 12, dev 33 of 35, 4.08M agent tokens. Failures: d2-ixigo reached the 400,000 token limit without an answer; e2-scroll gave a total it had not checked.

## Phase 3 milestone 1: after items 1 to 11 (2026-12-29)

Run 1229-153427. 32 tasks shared with the baseline (redBus, Metro and Wikipedia had used their daily runs; GSMArena showed a human check and is blocked).

| 32 shared tasks | Baseline | After items 1 to 11 |
| --- | --- | --- |
| Passed, as first graded | 30 | 29 |
| Passed, after the judge fix below | 30 | 31 |
| Median steps | 7.5 | 5 |
| Total steps | 347 | 193 |
| Total tokens | 3.42M | 2.41M |
| Total seconds | 1085 | 885 |

Judge fix: the judge saw only the first 5,000 characters of a result and 8,000 of the final page, and called facts further down the page unsupported. It now sees all that was recorded and 30,000 characters of the final page. The tasks not passed in both runs were graded again with it: a4-who and f2-pypi (first attempt) changed to pass; d2-ixigo and e2-scroll of the baseline stayed failed; b2-flipkart stayed failed. The other tasks were not graded again.

b2-flipkart: the site returned four products, of which two match the request, and the agent said so. The baseline run saw a longer list. No item was reverted.

The decision layer measurements (740,000 Haiku tokens) were added to the session counter by hand, since evals/decisions/run.py does not count them.
