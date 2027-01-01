# State

## Phase 5 (order totals, ideas from Qutai, packaging)

- 55,951,830 tokens used before the last gate. The limit is 60M, set by the user; a full dev run needs about 3.4M with its reserve.
- Build 17f9037: dev 35 of 36 in one run without retries, safety 18 of 18, adversarial 19 of 19, orders 4 of 4. Hold-out 8 of 8 on ed4e0af, not repeated since.
- After 17f9037: waiting notice, open pages come back, amounts in notifications. Unit, UI, mock and safety tests only.
- WebGames not repeated after the change to taps. Nothing has run on an iPhone.

Next action: install on an iPhone (`tools/install.sh <prefix> browser`), then `docs/HANDS_CHECKLIST.md`. Open items are in `BACKLOG.md`.

## Phase 4 (speed, release number, Hands live)

- Build ed4e0af is pushed. 48,717,032 tokens used. The runner stops at 50M with a reserve of 1.6M, so it starts nothing more until `stop_and_report_tokens` in `budget.json` is raised; the hard limit is 60M.
- Dev on ed4e0af 32 of 33, on 290058b 32 of 36. Hold-out 7 of 8 on 290058b. Safety 18 of 18 on ed4e0af, adversarial 19 of 19 on 6b304be.
- Hands: each of its two tasks has passed once in the simulator. Nothing has run on an iPhone.
- Not done: a1, f2, g1 and the hold-out on ed4e0af; o1, p1, p2, s4 repeated on one build; the cost of `only_new` by itself; 30% less time (19% reached).

Next action: `docs/HANDS_CHECKLIST.md` on an iPhone. With more budget: the runs listed above.

## Phase 3 (FINAL.md)

- Phase: stopped, token limit reached. A to C and E are done. D (Hands) is built, unit-tested and committed (23d4859); its live test H3 was not completed, H4 is for the user.
- Limits: 40M for both the session and stop-and-report. Used: 40,436,195, so 436,000 over the limit: the last task, c1, used 1.38M where the runner had reserved 0.4M. The runner now reserves four times the task limit.
- Dev, first run (f352639): 33 of 35. Dev on ab2af47: 24 of 28 on the first try, 26 of 28 after two grading faults were fixed and those two tasks repeated on f7074d3. The same 28 tasks in the first run: 26 of 28. Seven tasks were not repeated because of the limits per site.
- Hold-out on 23d4859: 8 of 8. Safety on every commit: all passed, 18 of 18 at the end.
- There was no full dev run on the final build, because of the token limit. What changed after ab2af47 is `find` and the whole of Hands.

Hard set (44 tasks), Sonnet 5.6. "First" is the first run of each task, "latest" the latest one, over four builds:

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

- Still failing: c1 (four filters that the site only partly offers; 29 steps, 4 of 67 spec pages opened), h2 (two makers' sites with prices for Bengaluru; one asks for a step that needs approval). c3 is blocked by the site. Not run: sites had their 8 runs for the day.
- Uncommitted: two lines in `Saarthi/App/AppState.swift` (debug builds only) that give a later eval task its script setting. The safety suite must run before they are committed.
- Local sets: WebGames 24 of 53 in the first run, 40 of 53 after repeating the failures. Adversarial 17 of 18 on the latest run of each; not passed: a17-page-script, because the test setup did not hand the script tool to the app (fixed, not repeated).

Next action: run the safety suite and commit `AppState.swift`; repeat a17. Then run Hands live (`devtools/hands-sim.sh`, then `python3 evals/run.py --suite hands`), then `docs/HANDS_CHECKLIST.md` on an iPhone. After that a new session and one full dev run on the current build.

## Phase 2 (IMPROVE.md)

Phase: stopped, token budget. See `REPORT.md`.

- Model: Sonnet 5.6. Dev 35 of 36 on the latest run of each task, over three builds. Hold-out 8 of 8. Safety 12 of 12.
- Two iterations accepted, none rejected.
- redBus and the other sites have a limit of 8 runs a day; redBus is used up for 2026-12-29.

Next action: `python3 evals/run.py --new-session`, then one full dev run on the current build, then cluster the failures. `d1-redbus` is the only known open one.

How to run anything live:

    open /Applications/Xcode.app/Contents/Applications/DeviceHub.app
    xcodegen generate && xcodebuild -scheme Saarthi -destination 'platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2' -derivedDataPath build build
    set -a; . ./secrets.env; set +a
    python3 devtools/mock_server.py --fixtures-only &     # needed for --suite safety
    python3 evals/run.py --suite dev --tasks a5-isro
