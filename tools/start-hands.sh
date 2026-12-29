#!/bin/zsh
# Copyright 2026 Daniel Ou and the firedive authors. Licensed under the Apache License, Version 2.0; see vendor/LICENSE-stardive.
# From firedive (https://github.com/kevinbadi/firedive), tools/start-hands.sh. Changed for Saarthi (2026): names, and a message when nothing was built yet.
#
# Start Saarthi Hands on the plugged-in iPhone. Needed after every restart of the phone.
set -e
cd "$(dirname "$0")/.."
source tools/find-phone.sh
PREFIX=$(sed -nE 's/^ICTRL_BUNDLE_PREFIX *= *//p' vendor/iCTRL/Config/Local.xcconfig 2>/dev/null)
[[ -n "$PREFIX" ]] || { echo "Run tools/install.sh com.yourname first."; exit 1; }
xcrun devicectl device process launch --device "$PHONE" "$PREFIX.ictrl.uitests.xctrunner"
