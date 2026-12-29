# State

## Phase 3 (FINAL.md)

- Phase: B, items 1 to 18 of TAKEAWAYS.md, one commit each.
- Baseline (2026-12-29, commit 2d236bc, Sonnet 5.6): dev 33 of 35 (redBus not run, daily limit), safety 12 of 12. Median 8 steps, 60,916 tokens, 3.08 s per step, $0.038 per task. Not passed: d2-ixigo, e2-scroll.
- Milestone 1 (after item 11): 31 of 32 shared tasks against 30 of 32, 29% fewer tokens. See LOG.md.
- Budget plan: items 12 to 18, then phase C, then one dev run that covers both; the 15M limit does not allow a dev run after each.
- Next action: see `git log`; the next item is the first one without a commit. After item 11 and after item 18 run dev and safety and compare with `evals/stats.py`.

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
