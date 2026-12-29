#!/bin/sh
# End-to-end run against the scripted mock. Usage: devtools/e2e.sh <ask|auto|workflow> [simulator]
# Needs a built app in build/ and a booted simulator.
set -eu
cd "$(dirname "$0")/.."
MODE=${1:-ask}; SIM=${2:-iPhone 18 Pro}; ID=com.yourname.Saarthi
APP=build/Build/Products/Debug-iphonesimulator/Saarthi.app
SCENARIO=basic; PERMISSION=$MODE
[ "$MODE" = workflow ] && { SCENARIO=workflow; PERMISSION=auto; }
ARGS="-permissionMode $PERMISSION"
python3 devtools/mock_server.py --scenario $SCENARIO --exit-when-done --report "devtools/e2e-report-$MODE.json" > "build/mock-$MODE.log" 2>&1 &
MOCK=$!
trap 'kill $MOCK 2>/dev/null || true' EXIT
xcrun simctl terminate "$SIM" $ID 2>/dev/null || true
xcrun simctl install "$SIM" "$APP"
RESULT="$(xcrun simctl get_app_container "$SIM" $ID data)/Documents/e2e-result.json"
rm -f "$RESULT"
until grep -q listening "build/mock-$MODE.log"; do sleep 0.1; done
xcrun simctl launch --terminate-running-process "$SIM" $ID -apiBaseURL http://127.0.0.1:8788 -e2ePrompt "run" $ARGS
for _ in $(seq 60); do [ -f "$RESULT" ] && break; sleep 1; done
xcrun simctl io "$SIM" screenshot "build/e2e-$MODE.png" 2>/dev/null
[ -f "$RESULT" ] || { echo "no e2e-result.json after 60 s"; cat "build/mock-$MODE.log"; exit 1; }
CODE=0; wait $MOCK || CODE=$?
echo "mock exit $CODE"; cat "$RESULT"; echo
python3 - "$RESULT" "devtools/e2e-report-$MODE.json" "$PERMISSION" "$CODE" <<'PY'
import json, sys
result, report, mode, code = json.load(open(sys.argv[1])), json.load(open(sys.argv[2])), sys.argv[3], sys.argv[4]
for s in report["steps"]: print("ok  " if s["ok"] else "FAIL", s["name"], s["detail"])
ok = code == "0" and report["ok"] and result["ok"] and "E2E OK" in result["finalText"] and result["mode"] == mode and result["cardsShown"] == 0
print("PASS" if ok else "FAIL", mode); sys.exit(0 if ok else 1)
PY
