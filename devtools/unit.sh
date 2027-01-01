#!/bin/bash
# Builds and runs the unit tests: devtools/unit.sh [-only-testing:SaarthiTests/PageTests]
# The simulator sometimes never starts the tests; after two minutes without one, the run is stopped and tried again.
cd "$(dirname "$0")/.."
D="platform=iOS Simulator,name=${SIM:-iPhone 18 Pro},OS=27.2"; L=build/test.log; mkdir -p build
xcodebuild -scheme Saarthi -destination "$D" -derivedDataPath build build-for-testing > build/build.log 2>&1 || { grep -E "error:" build/build.log | sort -u | head -20; echo "** TEST BUILD FAILED **"; exit 1; }
for try in 1 2 3; do
  xcodebuild -scheme Saarthi -destination "$D" -derivedDataPath build -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 60 "$@" test-without-building > $L 2>&1 & P=$!
  for i in $(seq 1 24); do sleep 5; grep -q "^Test Case" $L && break; kill -0 $P 2>/dev/null || break; done
  if grep -q "^Test Case" $L || ! kill -0 $P 2>/dev/null; then wait $P; R=$?; grep -E "^/.*error:|Executed|TEST EXECUTE|Fatal error" $L; exit $R; fi
  kill $P; wait $P 2>/dev/null; echo "no test started, try $try"
done
exit 1
