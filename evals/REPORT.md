# Improvement loop report, 2026-12-29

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
