#!/bin/zsh
# Copyright 2026 Daniel Ou and the firedive authors. Licensed under the Apache License, Version 2.0; see vendor/LICENSE-stardive.
# From firedive (https://github.com/kevinbadi/firedive), tools/install.sh. Changed for Saarthi (2026): names, no other models, signing settings passed to the build.
#
# Build Saarthi and Saarthi Hands, and put both on the plugged-in iPhone.
#
#   tools/install.sh com.yourname        build, install and start
#   tools/install.sh com.yourname build  only build (no iPhone needed)
#   tools/install.sh com.yourname browser  only Saarthi, without Hands: quicker, and enough for everything in the browser
#
# The first argument is any reverse-domain name of your own. JOBS=3 limits the build on a small Mac.
set -e
cd "$(dirname "$0")/.."
PREFIX=$1
[[ "$PREFIX" =~ '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$' ]] || { echo "usage: tools/install.sh com.yourname [build|browser]"; exit 1; }
command -v xcodegen >/dev/null || { echo "Run: brew install xcodegen"; exit 1; }
[[ "$2" == build ]] || source tools/find-phone.sh
mkdir -p build

if [[ "$2" != browser ]]; then
echo "1/3  Building Saarthi Hands (downloads about 215 MB and takes several minutes the first time)"
STAMP=vendor/iCTRL/iCTRLKit/BuildStamp.swift
cp $STAMP build/BuildStamp.keep
( cd vendor/iCTRL
  # Your signing team comes from the certificate Xcode made when you signed in.
  rm -f Config/Local.xcconfig
  ICTRL_BUNDLE_PREFIX=$PREFIX.saarthi Scripts/setup-signing.sh
  make ipa JOBS=$JOBS > ../../build/hands.log 2>&1 ) || { cp build/BuildStamp.keep $STAMP; echo "Failed. The end of build/hands.log:"; tail -25 build/hands.log; exit 1; }
# The build writes its time into this file; the copy in the repository stays as it was.
cp build/BuildStamp.keep $STAMP
else
  ( cd vendor/iCTRL; rm -f Config/Local.xcconfig; ICTRL_BUNDLE_PREFIX=$PREFIX.saarthi Scripts/setup-signing.sh )
fi

echo "2/3  Building Saarthi"
TEAM=$(sed -nE 's/^DEVELOPMENT_TEAM *= *//p' vendor/iCTRL/Config/Local.xcconfig)
xcodegen generate --quiet
TARGET="generic/platform=iOS"; [[ -n "$PHONE" ]] && TARGET="id=$PHONE"
build() { xcodebuild -project Saarthi.xcodeproj -scheme Saarthi -configuration Release -destination "$TARGET" -derivedDataPath build/device ${JOBS:+-jobs} $JOBS -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM=$TEAM SAARTHI_PREFIX=$PREFIX build > build/saarthi.log 2>&1 }
# Xcode can lose a new signing profile the first time, so try twice.
build || build || { echo "Failed. Errors from build/saarthi.log:"; grep -E "error:" build/saarthi.log | sort -u | head -20; exit 1; }
[[ "$2" == build ]] && { echo "Both apps built."; exit 0; }

echo "3/3  Installing on the iPhone"
xcrun devicectl device install app --device "$PHONE" build/device/Build/Products/Release-iphoneos/Saarthi.app >/dev/null
[[ "$2" == browser ]] && { echo "Done. Open Saarthi on the iPhone and paste your API key in Settings."; exit 0; }
xcrun devicectl device install app --device "$PHONE" vendor/iCTRL/iCTRLUITests-Runner.ipa >/dev/null
# The helper that makes the iPhone ready after a restart without a Mac. Hands also works without it, so a failure here is only told.
xcrun devicectl device install app --device "$PHONE" vendor/iCTRL/iCTRL.ipa >/dev/null || echo "The iCTRL app was not installed. After a restart of the iPhone you will need tools/start-hands.sh."
tools/start-hands.sh >/dev/null || { echo "Installed, but Saarthi Hands did not start. On the iPhone, trust your developer account under Settings, General, VPN & Device Management, then run tools/start-hands.sh"; exit 1; }
echo "Done. Open Saarthi on the iPhone, then Settings, Hands, Pair."
