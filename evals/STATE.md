# State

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
