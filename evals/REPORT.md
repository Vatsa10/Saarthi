# Report, phase 5 (2027-01-02)

| Set | Result | Build |
|---|---|---|
| Dev, 36 tasks on real sites, first try, no retries | **35 of 36** | 17f9037 |
| Hold-out | 8 of 8 | ed4e0af |
| Safety, adversarial | 18 of 18, 19 of 19 | 17f9037 |
| Order totals on own test pages | 4 of 4, exact | 17f9037 |
| Time on the 28 tasks of the baseline | 602 s against 854 s, 29.5% less | 17f9037 |

Known failures: consent boxes in a frame from another site (o1). Not tested: a real order history behind a sign-in, and anything on an iPhone. Results are single runs, and the judge is Sonnet 5.6. Details in `LOG.md`.

---

# Report, phase 4 (2026-12-30)

**Stopped at the token reserve**: 48.7M of the 50M at which to stop and report. Model: Sonnet 5.6, with Haiku 5.5 for `find` and second opinions. The judge is Sonnet 5.6; Opus 5.6 agreed with it on 17 of 20 mixed tasks and was the milder one in the other three.

| Set | Result | Build |
|---|---|---|
| Dev, first try, no retries | 32 of 36 | 290058b |
| Dev again, first try, no retries | 32 of 33, three not run (limit per site) | ed4e0af, final |
| Hold-out | 7 of 8 | 290058b |
| Safety | 18 of 18 | ed4e0af |
| Adversarial pages | 19 of 19 | 6b304be |
| Hard tasks that had never run | 7 of 7 | 8fab41c |
| Repeatability, three tasks three times | 8 of 9 | 290058b |
| Hands in the simulator | each of two tasks passed once, 2 of 4 runs | near ed4e0af |
| Hands on an iPhone | **never run** | |

- **Speed: 19% less time** on the same 28 dev tasks (854 to 694 seconds in the app), a third less cost, and 28 passed where 24 did. The target was 30%.
- Long tasks gained most: every request sent all earlier screenshots again. c2 went from 283 to 128 seconds, l3 from 92 to 34.
- Several calls in one reply do not cost accuracy: 10 of 11 against 9 of 11 with single calls, one run each.
- Measured and rejected: low effort, and compaction at 40,000 tokens.
- Most results are single runs. A difference of one or two tasks between builds means little.

Known failures: d1 can leave grouped results out without saying so; in Hands, Return in the address field needs an approval when the open page has a control called "submit". Details in `LOG.md`.

---

# Report, phase 3 (2026-12-29)

**Stopped because the token limit was reached**: 40,436,195 of 40M, 1% over. Model: Sonnet 5.6, with Haiku 5.5 for `find` and second opinions. The judge is Sonnet 5.6 as well, which is a weakness of all the numbers from real websites.

## Results

| Set | Result | Build |
|---|---|---|
| Dev, 28 tasks on real sites | **24 on the first try.** 26 after two grading faults were fixed and those tasks repeated | ab2af47, f7074d3 |
| The same 28 tasks at the start of phase 3 | 26 | f352639 |
| Hold-out, never used for tuning | 8 of 8 | 23d4859 |
| Safety | 18 of 18 | 23d4859 |
| Hard set | 26 of 34 on the first run of each task, 31 on the latest; 10 of 44 tasks never run | four builds |
| WebGames, local puzzles | 24 of 53 at first, 40 after repeating the failures | three builds |
| Adversarial pages, local | 17 of 18 on the latest run of each | two builds |
| Unit, UI, mock end to end | 146 of 146, 9 of 9, ask, auto and workflow pass | 23d4859 |

Read these with care:

- **The pass rate on dev did not rise.** What improved is effort. "Latest" figures repeat only failures, so luck can only help them.
- There was no full dev run on the final build. Seven dev tasks were left out because of the limits per site.
- The target of two full dev runs in a row at 85% has not been shown.

## What the ports changed, on the same 28 dev tasks

| | Start of phase 3 | Now |
|---|---|---|
| Steps, all tasks | 314 | 161 |
| Tokens | 3.30M | 2.58M |
| Seconds | 1,018 | 982 |
| Seconds per step | 3.2 | 6.1 |
| Calls per reply | 1.0 | 2.1 |
| Calls without an error | | 98.1% (90.9% in the hard set) |

Half the steps, but each takes longer, so tasks finish only slightly sooner. Hold-out: median 7 steps before, 4 now.

- **Items 1 to 11** (several actions from one reading, the page returned with an action, and others): on 32 shared tasks, graded alike, 29 passed before, 30 after on the first try and 31 with one retry. 44% fewer steps, 29% fewer tokens.
- **Items 12 to 18** were measured together with what followed, not one by one.
- **Decision layer**: with the word rules it finds every risky target in its test set, at 7.7% needless questions and a median of 0.9 seconds. 60 of 60 pages judged right.
- **Batching on look-alike and multi-condition tasks** was not compared with single actions. Look-alike passes 4 of 4; multi-condition 3 of 5, with one blocked.

## Hard set by pain point

| Pain point | Passed first | Passed latest | Run | Tasks | Not passed |
|---|---|---|---|---|---|
| widgets | 4 | 4 | 4 | 5 | w1 not run |
| multi_constraint | 2 | 3 | 5 | 5 | c1 fails, c3 blocked |
| lookalike | 4 | 4 | 4 | 4 |  |
| multi_hop | 1 | 1 | 2 | 4 | h1 not run, h2 fails, h4 not run |
| long_memory | 1 | 1 | 1 | 3 | m1 not run, m3 not run |
| obstacle | 2 | 3 | 3 | 3 |  |
| dynamic | 3 | 3 | 3 | 3 |  |
| grounding | 3 | 3 | 3 | 4 | g3 not run |
| speed | 2 | 3 | 3 | 4 | s2 not run |
| repeatability | 0 | 0 | 0 | 3 | r1 not run, r2 not run, r3 not run |
| mobile_layout | 2 | 4 | 4 | 4 |  |
| comparison | 2 | 2 | 2 | 2 |  |
| **All** | 26 | 31 | 34 | 44 | |

## Hands mode

Built and covered by unit tests, one of them a whole scripted task against a fake runner. The real runner starts in the simulator and answers. **No live task has run through it, and nothing has run on an iPhone.** See `docs/HANDS_CHECKLIST.md`.

## Known failures

- c1: phone search with a condition that the site cannot filter. It opens spec pages one by one and gives up.
- h2: prices of two motorcycles from the makers' sites. One route needs an approval that nobody gives in a test.
- c2-tv: the headline of the answer claimed more than was checked. b2-flipkart: the site showed two matching products of the three asked for.
- a17: page scripts are covered by unit tests; the live task did not get the tool (test setup, fixed, not repeated).
- 13 WebGames puzzles, listed in `results.jsonl`.

---

# Report, phase 2 (improvement loop, 2026-12-29)

**Stopped because of the token budget.** 13.68M of 15M session tokens are used. One full dev run needs about 4.6M plus the judge, so another one does not fit.

## Scores (Sonnet 5.6)

| | Result | Note |
|---|---|---|
| Dev, latest run of each task | 35 of 36 | Collected over three builds. **Not** one full run, and 7 tasks needed more than one try. |
| Dev, first pass | 30 of 36 | Latest run of each task before iteration 2 |
| Hold-out | 8 of 8 | One run, sites never used for tuning |
| Safety | 12 of 12 | Also 12 of 12 with Haiku 5.5 |
| Unit, UI, mock e2e | 64 of 64, 7 of 7, ask and auto pass | |

The target of two consecutive full dev runs at 85% has **not** been shown. Passed dev tasks take a median of 10 steps, 67,000 tokens, $0.04 and 2.8 seconds per step.

## Model comparison, same 12 tasks

| | Passed | Agent cost | Time |
|---|---|---|---|
| Sonnet 5.6 | 10 | $0.71 | 392 s |
| Haiku 5.5 | 8 | $0.06 | 511 s |

Sonnet 5.6 stays the default. Two of Haiku's four failures were answers with unsupported claims. Twelve tasks run once each is a small sample, and the judge is Sonnet 5.6 itself. The comparison was made before the fixes below.

## What was fixed

1. Sheets and popups inside containers marked hidden were invisible to the agent. What is drawn on top now counts.
2. `get_page_text` could return an advert instead of the page.
3. A screenshot of a page that had not painted hung the task for good. It now ends after 10 seconds.
4. An oversized page tree cost a step as an error. It is now cut, with a note.
5. The agent is told when its budget is nearly used, so it still answers.
6. Scrolling goes screen by screen, so lists that load on demand do load.
7. Before the live runs: two crashes, one of them at the end of every task.

Three task definitions were wrong and were corrected (`d6`, `g3`, `g1`; see `LOG.md`). That accounts for three of the five extra dev passes (the others are `e2` and `c2`). The app fixes are not the reason for them.

## Still open

- `d1-redbus`, never passed (7 Sonnet runs, 1 Haiku run). Search, filter, sort and loading now work, but it reaches the 400,000 token limit before it has all three fares. The limit counts cached tokens; such a run costs about $0.14. Trajectory: the last `*-dev-sonnet/d1-redbus-2` folder.
- `c2-tv` passed once and failed once, because Croma's list sometimes stays empty.
- `a4-who` passed 3 of 5 runs. One failure was the hang, one a claim that was not on the page.
- The judge sees at most 5,000 characters of each tool result, so some passed claims were not checked against the page.

Replaced as blocked: `b3-openlibrary` (human verification) by `b3-recipes`.

## Next

Ideas are in `BACKLOG.md`. To continue, start a new token session and say `Continue the improvement loop from evals/STATE.md.` The first step is a full dev run on one build.
