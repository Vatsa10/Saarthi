#!/bin/bash
# Runs Saarthi Hands (vendor/iCTRL) in the booted iOS Simulator and leaves it running, for live tests of Hands without an iPhone.
#
#   devtools/hands-sim.sh                         build (215 MB download the first time) and run; Ctrl-C ends it
#   python3 evals/run.py --suite hands            in a second terminal, with the API key in the environment; paid
#
# iOS asks once whether the runner may send notifications: allow it. Leave the app "iCTRLUITests-Runner" open in the app switcher.
# The first pairing after the start is accepted without a question. That is the runner's own switch for debug runs; an iPhone always asks.
set -e
cd "$(dirname "$0")/.."
SIM="${SIM:-iPhone 18 Pro}"; W=build/hands-sim
# A copy, so that vendor/ stays as it is.
mkdir -p $W; rsync -a --exclude Frameworks --exclude Config/Local.xcconfig vendor/iCTRL/ $W/src/
cd $W/src
printf 'DEVELOPMENT_TEAM = \nICTRL_BUNDLE_PREFIX = com.yourname.saarthi\n' > Config/Local.xcconfig
IDEVICE_WITH_SIM=1 Scripts/fetch-idevice.sh
xcodegen generate --quiet
D="platform=iOS Simulator,name=$SIM"
xcodebuild -project iCTRL.xcodeproj -scheme iCTRL -destination "$D" -derivedDataPath ../dd build-for-testing > ../build.log 2>&1 || { grep -E "error:" ../build.log | sort -u | head; exit 1; }
echo "Running. Ctrl-C ends it."
TEST_RUNNER_ICTRL_ALLOW_AUTH_ONCE=1 xcodebuild test-without-building -xctestrun ../dd/Build/Products/*.xctestrun -destination "$D" > ../run.log 2>&1
