#!/usr/bin/env bash
# Gebruik: scripts/screenshots.sh <PoloPilot.app> <simulator-id> <map>
set -euo pipefail
APP="$1"; DEVICE="$2"; OUT="$3"; ID=nl.polopilot.app
mkdir -p "$OUT"
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl status_bar "$DEVICE" override --time "9:41" --batteryState charged --batteryLevel 100 || true
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl privacy "$DEVICE" grant location "$ID"
for screen in start rit waarschuwing pauze ritten tanken instellingen; do
  xcrun simctl terminate "$DEVICE" "$ID" 2>/dev/null || true
  xcrun simctl launch "$DEVICE" "$ID" -demo "$screen"
  sleep 5
  xcrun simctl io "$DEVICE" screenshot "$OUT/$screen.png"
done
# De laatste start moet nog draaien, anders is de app gecrasht.
RUNNING=$(xcrun simctl spawn "$DEVICE" launchctl list)
grep -q "$ID" <<<"$RUNNING" || { echo "::error::De app draait niet meer"; exit 1; }
