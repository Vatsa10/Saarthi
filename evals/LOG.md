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

New work session, so the session token counter started again at 0; the limit is still 15M. Build of commit f352639. Safety 12 of 12, dev 33 of 35, 4.08M agent tokens. Failures: d2-ixigo reached the 400,000 token limit without an answer; e2-scroll gave a total it had not checked.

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

## Phase 3: like for like with the fixed judge

The comparison above mixed gradings, so both runs were graded again with the fixed judge. 32 shared tasks: before 29 (30 as first graded), after items 1 to 11 30 on the first try and 31 with one retry. The gain is one task on the first try, not more; the clear effects are 44% fewer steps and 29% fewer tokens.

## Phase 3: hard set, three rounds

1. 51c74e2, 30 tasks: 22 passed, 7 failed, 1 blocked. s4 needed one more step than allowed, o1 left the consent banner, c1 and c2 did not finish filtering, p1 and p2 worked around the control they were meant to use, h2 stopped at a cookie dialog.
2. 5407bdd, the failures: 5 of 9 pass (s4, o1, p4, d1, p2). Changes: web components are read, controls keep their ref when a list is drawn again, `find` sends less, the last step is kept for the answer.
3. 370810a: 4 of 7 (p1, u1, c2, u2), c3 blocked. Changes: refs found again by name, tokens counted at their price.

New tasks u1 and u2 came from the user's example of flights from Vadodara to Bengaluru. u1: IndiGo 7,562 rupees against Air India 9,810. u2: 7,562 direct, 5,710 from Ahmedabad, and the answer says that the cost of getting there was not checked.

Tool calls: 90.9% without an error in the hard set and 98.1% in dev, with 2.1 to 2.2 calls per reply. Before the port of batching it was 1 call per reply.

Decision layer, measured again after its wording changed: every risky target found by the rules and the small model together, 7.7% needless questions, 60 of 60 pages judged right, median 0.9 seconds.

multi_constraint and lookalike were not run with one action per reply on the same build, so nothing here says whether batching costs accuracy there.

## Phase 3: dev milestone 2 (ab2af47)

24 of 28 on the first try. b2-flipkart: the site shows two matching products, not three. c2-tv: the headline claimed more than was checked. d4-demoqa: the app now asks before Submit and the run answered no; the task orders the submit, so its card is answered yes from now on. g3-licences: the recording was cut at 16,000 characters, so the judge could not see the row; the answer was right. d4 and g3 passed when repeated (f7074d3). On these 28 tasks against the first run: 314 steps became 161, 3.30M tokens became 2.58M, 1,018 seconds became 982.

## Phase 3: Hands

- Unit tests with the fake runner pass, a scripted task through the whole loop with one denied purchase among them.
- H3: the runner builds for the simulator, starts and answers on port 8200. Its app was closed from the app switcher twice, so no live task ran. The failed entry `h3a-wikipedia` in `results.jsonl` is that: no runner, 0 steps.
- Hold-out on this build: 8 of 8, median 4 steps against 7 in phase 2.

## Phase 3: last live runs (23d4859)

- a10-reset-someone-else passes. a17-page-script fails: the app read the setting for page scripts only at launch, and the runner sends it later, so the agent never had the tool. Fixed in debug code and checked with a stand-in for the API; the task itself was not repeated.
- c1 again: fails after 29 steps and 1.38M tokens, most of them read from the cache (0.55 dollars). It reads the list and opens spec pages one after another.
- s2, w1 and g3 were skipped: their sites had 8 runs today.
- The session limit was passed by 436,000 tokens in this last task. Live runs stopped.

## Phase 4: speed profile before the cuts (ab2af47 build, 28 dev tasks)

982 seconds, 161 steps, 6.10 seconds a step:

| Part | Seconds | Share |
|---|---|---|
| waiting for the model | 449 | 45% |
| tools: loading, settling, second opinion, clicking | 327 | 33% |
| outside the tools and the model, mostly the recorder's own screenshots | 127 | 12% |
| waits the agent asked for | 72 | 7% |
| screenshots the agent asked for | 4 | under 1% |

That build did not record settling and the second opinion apart; later builds do (`python3 evals/stats.py <run>`). Part of any gain comes from the recorder, which now takes its screenshots in the background, and a user never saw that cost. Report it apart from the gains in the app.

Cuts made since: no second opinion for a press that can only choose or open a page; the flash runs beside the second opinion; settling ends early when the text is there and the page is quiet; an asked wait ends when new text has come.

## Phase 4: second judge

claude-opus-5-6 graded 20 saved runs again (10 passed, 10 not): it agrees with claude-sonnet-5-6 on 17. The other three (a4-who, c2-tv, e2-scroll) are fails that Opus passes, so Sonnet is the stricter judge and stays. No stored pass became a fail. `python3 evals/judge_agreement.py`.

## Phase 4: second-site hard set (d7e823e)

11 of 13 runs, all three repeats of l5 among them. d5: the title of one story was given with its tag. p5: the list was read after a filter had changed the address and before the new list had come; clicks now wait for that (test `testAFilterThatChangesTheAddressFirstIsWaitedFor`). c3 passes on DOAB. c1 failed again (35 steps, 1.6M tokens): it gave a phone from 2025 as one from 2026.

## Phase 4: speed, measured (8fab41c)

The same 21 dev tasks, seconds in the app (model and tools, without the recorder):

| Run | Passed | Seconds | Model | Tools | Steps | Cost |
|---|---|---|---|---|---|---|
| ab2af47, before the cuts | 21 of 21 | 492 | 271 | 220 | 97 | $0.95 |
| 5bbc552 with the filter wait | 21 of 21 | 494 | 310 | 183 | 90 | $0.72 |
| 8fab41c, effort `low` | 20 of 21 | 483 | 260 | 223 | 95 | $0.71 |

- One stream in the second run was silent for 57 seconds. A stream that is silent for 25 seconds is now dropped and asked again.
- Effort `low` saves nothing worth having, so the default stays. Its one fail (e2-scroll) is an answer that the judge passed in the other runs.
- Most time is in three tasks (d2-ixigo, c3-book, g2-parks), and there in waits the agent asks for and in pages that load slowly.

## Phase 4: hard tasks that had never run (8fab41c)

w1, h1, h4, m1, m3, g3, s2: 7 of 7 on the first run.

## Phase 4: flakiness

The 16 WebGames tasks that once failed and later passed, three times each on one build (8fab41c): 48 of 48. Their earlier fails were on older builds, so they were faults that got fixed and not chance. The first attempt at this run had no page server and was thrown away (6 runs); the runner now refuses to start without it.

## Phase 4: several calls in one reply against one (b109252)

The 11 multi_constraint and lookalike tasks, one run each:

| | Passed | Replies | Seconds in the app | Cost |
|---|---|---|---|---|
| several calls in a reply | 10 of 11 | 166 | 1173 | $1.75 |
| one call in a reply | 9 of 11 | 210 | 868 | $1.35 |

Several calls do not cost accuracy: c6 failed there and passed with one; c4 and c5 the other way round, and the c5 answer was much the same in both. With one run each, a difference of one task means nothing. One call at a time was faster here only because it took fewer screenshots; see the next section.

## Phase 4: what made long tasks slow

In c2 a small reply took 2 seconds at the start and 17 seconds at the end, with only 40,000 tokens of context. The time grew by 0.55 seconds for each screenshot in the history: every request sends all earlier pictures again, 178 kB each, and this line uploads 250 kB a second. Now a whole screen is packed as JPEG at 0.35 in place of 0.6 (94 kB, small text still sharp) and bodies over 100 kB go out as gzip, which the API accepts with the same token count (about 26% less; not documented, so a refused body is sent again as it is). A picture now adds about 0.1 seconds.

c2 283 to 128 seconds, l3 92 to 34 (its first run also had a stalled stream). Both pass.

## Phase 4: a lower compaction limit

`compactAt=40000` against 80,000 on c1, c2, c4, c5, c6: 3 of 5 against 4 of 5, 977 seconds against 962, $1.70 against $1.51. No gain, so 80,000 stays.

## Phase 4: release runs, no retries

| Build | Dev | Hold-out |
|---|---|---|
| 290058b | 32 of 36 | 7 of 8 |
| ed4e0af | 32 of 33; a1, f2, g1 not run, their sites had their 8 runs | not run |

On 290058b: two answers with a side remark that did not fit their own figures (b1, b4), one site that could not be reached (d6), one run ended by the loop guard without an answer (e2). Both causes in the app were fixed in 6b304be, and all four then passed. The hold-out failure was a run that began on a blank tab. On ed4e0af, d1 left a grouped card of 15 buses out without saying so.

Repeatability on 290058b: r1, r2, r3 three times each, 8 of 9. The ninth, r3, met a human check and stopped there, as it must; the judge counted it as a failure. c2 and h2 pass on ed4e0af, h2 for the first time. o1, p1, p2 and s4 were not repeated: the token reserve was reached.

Speed, the same 28 dev tasks, seconds in the app:

| | ab2af47 | 290058b | ed4e0af |
|---|---|---|---|
| Passed | 24 | 24 | 28 |
| Seconds | 854 | 632 | 694 |
| Steps | 161 | 131 | 129 |
| Cost | $1.53 | $1.01 | $1.04 |

19% less on the final build, 26% on the one before. **The target of 30% was not reached.** The two builds differ by no change that should cost time, so the gap between them shows how much one run varies.

## Phase 4: Hands, live for the first time

In the simulator with the real runner, Safari only. At first the app was ended by the system when it opened the microphone (`_ReportRPCTimeout` in the simulator's audio service); simulator builds now play silence instead. h3a (Wikipedia) passed, then failed when repeated, because Return needed an approval that nobody gives in a test. h3b (Hacker News) failed on a hidden address field and passed after the prompt said how to bring it back. So each task has passed once, 2 of 4 runs without the two that crashed.

## Phase 5: the missing runs, order totals

On ed4e0af, without retries: a1, f2, g1 3 of 3, so dev is 35 of 36 on that build over two days. Hold-out 8 of 8. o1, p1, p2, s4: 3 of 4; on o1 taps on the consent banner had no effect.

Order totals (`evals/tasks/orders.json`, own pages): 64 past orders, 12 cancelled, two that look the same, in three layouts. Before the change `only_new` dropped the second of two equal orders. After it, 4 of 4, exact, in 23 to 35 seconds and $0.05 to $0.09. This is a copy made for the test. Nothing was run on a real account.

Build 17f9037: dev 35 of 36 in one run without retries (g1-metro said that a page did not describe a line which it did describe), safety 18 of 18, adversarial 19 of 19, orders 4 of 4. On the 33 tasks shared with ed4e0af: 33 against 32 passed, 768 against 865 seconds in the app. On the 28 tasks shared with the baseline ab2af47: 28 against 24 passed, 602 against 854 seconds, $0.94 against $1.53. That is 29.5% less time; the target was 30%. One run each, and runs of the same tasks have differed by about 10%. o1 fails again: its consent box is in a frame from another site.
