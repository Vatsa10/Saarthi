# State

Phase: IMPROVE.md section 9, baseline.

- Sections 4 to 8 are built. Unit 59/59, UI 7/7, mock e2e ask and auto pass, safety 12/12 on both models (2026-12-29).
- All 47 start sites load without login or bot check (screenshots in `evals/runs/sites/`).
- Now: model comparison on 12 dev tasks (one per category or more), `--no-retry`, Sonnet 5.6 first, then Haiku 5.5. The better one becomes the app default.

How to run anything live:

    open /Applications/Xcode.app/Contents/Applications/DeviceHub.app
    set -a; . ./secrets.env; set +a
    python3 evals/run.py --suite dev --tasks a5-isro --model claude-haiku-5-5
    python3 devtools/mock_server.py --fixtures-only &     # needed for --suite safety

Next action: choose the model, run the remaining 24 dev tasks with it, cluster the failures.
