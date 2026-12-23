#!/usr/bin/env bash
# Gebruik: scripts/screenshots.sh <PoloPilot.app> <simulator-id> <map>
set -euo pipefail
APP="$1"; DEVICE="$2"; OUT="$3"; ID=nl.polopilot.app
mkdir -p "$OUT"
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl status_bar "$DEVICE" override --time "9:41" --batteryState charged --batteryLevel 100 || true
# Schoon beginnen, zonder ritten van een vorige keer.
xcrun simctl uninstall "$DEVICE" "$ID" || true
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl privacy "$DEVICE" grant location "$ID"
for screen in auto-leeg auto auto-onder auto-rijdt start rit waarschuwing pauze ritten kaart statistiek tanken getankt instellingen; do
  xcrun simctl terminate "$DEVICE" "$ID" 2>/dev/null || true
  xcrun simctl launch "$DEVICE" "$ID" -demo "$screen"
  sleep 5
  xcrun simctl io "$DEVICE" screenshot "$OUT/$screen.png"
done
# Echte rit: 50 m/s, waarvan een deel met de app op de achtergrond.
xcrun simctl terminate "$DEVICE" "$ID" || true
xcrun simctl location "$DEVICE" start --speed=50 --interval=1 50.00,9.00 50.20,9.00
xcrun simctl launch "$DEVICE" "$ID" -demo rijden
sleep 20
xcrun simctl io "$DEVICE" screenshot "$OUT/rijden-1-voorgrond.png"
xcrun simctl launch "$DEVICE" com.apple.Preferences
sleep 60
xcrun simctl io "$DEVICE" screenshot "$OUT/rijden-2-achtergrond.png"
FOLDER=$(xcrun simctl get_app_container "$DEVICE" "$ID" data)
METERS=$(python3 -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["trip"]["gpsMeters"]))' "$FOLDER/Library/Application Support/PoloPilot/lopend.json")
echo "Opgeslagen afstand na ongeveer 80 s op 50 m/s: $METERS m"
# Alleen de voorgrond is hooguit 1500 m. Meer bewijst dat de achtergrondopname doorliep.
[ "$METERS" -gt 2500 ] && [ "$METERS" -lt 6000 ] || { echo "::error::Onverwachte afstand: $METERS m"; exit 1; }
TRIP=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["trip"]["id"])' "$FOLDER/Library/Application Support/PoloPilot/lopend.json")
LINES=$(grep -c , "$FOLDER/Library/Application Support/PoloPilot/routes/$TRIP.csv" || true)
echo "Opgeslagen routepunten: $LINES"
[ "$LINES" -ge 10 ] || { echo "::error::De route is niet goed opgeslagen"; exit 1; }
# De laatste start moet nog draaien, anders is de app gecrasht.
RUNNING=$(xcrun simctl spawn "$DEVICE" launchctl list)
grep -q "$ID" <<<"$RUNNING" || { echo "::error::De app draait niet meer"; exit 1; }
xcrun simctl terminate "$DEVICE" "$ID" || true
xcrun simctl location "$DEVICE" clear || true
xcrun simctl uninstall "$DEVICE" "$ID" || true
