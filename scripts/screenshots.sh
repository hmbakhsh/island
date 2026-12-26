#!/bin/bash
# Regenerates docs/images/. Island draws its own views with invented data (see
# Sources/Island/Shots.swift), then docs/art/compose.html puts each on a
# gradient. The Island you have running isn't touched.
# Needs cwebp (brew install webp) and a Chromium browser: CHROME=/path/to/binary.
set -euo pipefail
cd "$(dirname "$0")/.."

SHOTS=build/shots OUT=docs/images TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
if [[ -z "${CHROME:-}" ]]; then
  for app in "Helium" "Google Chrome" "Chromium" "Brave Browser" "Microsoft Edge"; do
    [[ -x "/Applications/$app.app/Contents/MacOS/$app" ]] && CHROME="/Applications/$app.app/Contents/MacOS/$app" && break
  done
fi
[[ -n "${CHROME:-}" ]] || { echo "No Chromium browser found; set CHROME." >&2; exit 1; }

swift build
# Whatever the time is here, draw it as if it were mid-morning.
shift=$((10#$(date -u +%H) - 10))
((shift > 12)) && shift=$((shift - 24))
export TZ="Etc/GMT$(printf '%+d' "$shift")"
mkdir -p "$SHOTS" "$OUT"
ISLAND_STATE_DIR="$TMP/state" ISLAND_CONFIG="$TMP/none.json" .build/debug/Island --shots "$SHOTS"

compose() { # name width height
  "$CHROME" --headless=new --user-data-dir="$TMP/browser-$1" --no-first-run --hide-scrollbars \
    --allow-file-access-from-files --force-device-scale-factor=2 --window-size="$2,$3" \
    --virtual-time-budget=3000 --screenshot="$TMP/$1.png" \
    "file://$PWD/docs/art/compose.html?$1&$(date +%H:%M)" 2>/dev/null
  cwebp -quiet -q 88 -m 6 "$TMP/$1.png" -o "$OUT/$1.webp"
  echo "$OUT/$1.webp"
}
compose home 1280 680
for name in message agents calendar notifications spotify composer sound focus; do compose "$name" 620 440; done
