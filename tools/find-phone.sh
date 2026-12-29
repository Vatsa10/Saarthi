# Copyright 2026 Daniel Ou and the firedive authors. Licensed under the Apache License, Version 2.0; see vendor/LICENSE-stardive.
# From firedive (https://github.com/kevinbadi/firedive), tools/find-phone.sh. Changed for Saarthi (2026): only this header.
# Sourced by the other scripts: sets PHONE to the plugged-in iPhone's UDID, unless it is set.
if [[ -z "$PHONE" ]]; then
  found=(${(f)"$(xcrun devicectl list devices --filter "connectionProperties.transportType == 'wired'" --hide-default-columns --columns UDID --hide-headers 2>/dev/null | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}')"})
  (( ${#found} == 1 )) || { echo "Plug in exactly one iPhone, unlock it and tap Trust. Or set PHONE=<its UDID>. (Found ${#found}.)"; exit 1; }
  PHONE=$found[1]
fi
