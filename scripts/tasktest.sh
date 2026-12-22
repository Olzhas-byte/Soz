#!/usr/bin/env bash
# Runs on a macOS runner after the simulator build: opens an old database and splits
# a few notes into tasks with the app's own code, then prints the results.
set -euo pipefail
app="${1:?path to Soz.app}"
log="$(mktemp)"

device="$(xcrun simctl list devices available | grep -E 'iPhone [0-9]+ Pro ' | tail -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')"
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"
xcrun simctl launch --console-pty "$device" com.olzhasbyte.soz -demo tasktest 2>&1 | tee "$log" | grep -E "TASKTEST|rror|implemented in both|Fatal" || true
if ! grep -q "TASKTEST OK" "$log"; then
  tail -60 "$log"
  exit 1
fi
