#!/usr/bin/env bash
# Gebruik: scripts/screenshots.sh <PoloPilot.app> <simulator-id> <map> <schermen|rit>
set -euo pipefail
APP="$1"; DEVICE="$2"; OUT="$3"; TASK="$4"; ID=nl.polopilot.app
mkdir -p "$OUT"
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl status_bar "$DEVICE" override --time "9:41" --batteryState charged --batteryLevel 100 || true
# Schoon beginnen, zonder ritten van een vorige keer.
xcrun simctl uninstall "$DEVICE" "$ID" || true
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl privacy "$DEVICE" grant location "$ID"
# Een pas gestarte simulator is minuten druk. Wacht daarom tot er meer staat dan het lege opstartscherm.
is_blank() { [ "$(stat -f %z "$1")" -lt 100000 ]; }
wait_for_screen() { # <bestand> <maximaal aantal seconden> <proces-id>
  local end=$((SECONDS + $2))
  while xcrun simctl io "$DEVICE" screenshot "$1" 2>/dev/null; is_blank "$1"; do
    if [ "$SECONDS" -ge "$end" ]; then
      echo "::error::$1 blijft leeg. Hier is de app mee bezig:"
      sample "$3" 3 -mayDie 2>/dev/null | head -n 90 || true
      top -l 2 -n 12 -o cpu -stats pid,command,cpu | tail -n 12 || true
      exit 1
    fi
    sleep 3
  done
}
# Valt het startscherm van de simulator zelf uit, dan is de app nog niet eens geopend. Even wachten en opnieuw.
# Een crash van de app geeft hier geen fout en valt dus gewoon op bij de controles erna.
start_app() {
  local answer
  for attempt in 1 2 3 4; do
    if answer=$(xcrun simctl launch "$DEVICE" "$ID" -demo "$1"); then awk '{print $NF}' <<<"$answer"; return; fi
    echo "Openen lukt niet, poging $attempt" >&2
    sleep 20
  done
  return 1
}

if [ "$TASK" = schermen ]; then
  # Het eerste beeld van een verse simulator duurt soms minuten, net als bij de rit hieronder.
  LIMIT=600
  for screen in auto-leeg auto-instellen auto auto-volkswagen auto-midden auto-onder auto-rijdt dashboard startvenster rit waarschuwing pauze ritten ritten-rijdt kaart toevoegen splitsen sluitcontrole zoeken rapport statistiek tankbeurten getankt opreis opreis-kaart checklist instellingen plekken nakijken instelhulp onderhoud voertuig terugroepactie auto-licht ritten-licht autodata autodata-verbonden autodata-inloggen leaseauto rapport-lease widgets verwijderd; do
    xcrun simctl terminate "$DEVICE" "$ID" 2>/dev/null || true
    PID=$(start_app "$screen")
    wait_for_screen "$OUT/$screen.png" "$LIMIT" "$PID"
    # Nog even voor kaarten en animaties, en dan de echte afdruk.
    sleep 4
    xcrun simctl io "$DEVICE" screenshot "$OUT/$screen.png" 2>/dev/null
    echo "$screen na $SECONDS s"
    LIMIT=60
  done
  # Het app-icoon: zit het in de app, en hoe ziet het eruit op het beginscherm van de iPhone?
  ICONS=$(xcrun assetutil --info "$APP/Assets.car")
  grep -q '"AppIcon' <<<"$ICONS" || { echo "::error::Het app-icoon zit niet in de app"; exit 1; }
  xcrun simctl terminate "$DEVICE" "$ID" || true
  sleep 4
  xcrun simctl io "$DEVICE" screenshot "$OUT/icoon.png" 2>/dev/null
  exit 0
fi

# Echte rit: 50 m/s, waarvan een deel met de app op de achtergrond. De simulator is soms traag, dus meet de tijd.
xcrun simctl terminate "$DEVICE" "$ID" || true
xcrun simctl location "$DEVICE" start --speed=50 --interval=1 50.00,9.00 50.40,9.00
BEGIN=$SECONDS
PID=$(start_app rijden)
wait_for_screen "$OUT/rijden-1-voorgrond.png" 600 "$PID"
sleep 15
xcrun simctl io "$DEVICE" screenshot "$OUT/rijden-1-voorgrond.png"
FOLDER=$(xcrun simctl get_app_container "$DEVICE" "$ID" data)
meters() { python3 -c 'import json,sys; print(int(json.load(open(sys.argv[1]))["trip"]["gpsMeters"]))' "$FOLDER/Library/Application Support/PoloPilot/lopend.json"; }
xcrun simctl launch "$DEVICE" com.apple.Preferences
sleep 30
BEFORE=$(meters)
sleep 60
METERS=$(meters)
TOTAL=$((SECONDS - BEGIN))
xcrun simctl io "$DEVICE" screenshot "$OUT/rijden-2-achtergrond.png"
echo "Opgeslagen afstand op de achtergrond: van $BEFORE naar $METERS m, na $TOTAL s op 50 m/s"
# Beide metingen zijn op de achtergrond gedaan. Meer dan de tijd toelaat zou dubbel geteld zijn.
[ $((METERS - BEFORE)) -gt 1500 ] && [ "$METERS" -lt $((TOTAL * 50 + 500)) ] || { echo "::error::Onverwachte afstand: $BEFORE naar $METERS m"; exit 1; }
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
