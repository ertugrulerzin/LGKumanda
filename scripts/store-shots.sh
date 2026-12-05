#!/bin/bash
# App Store screenshots: phone captures from ScreenshotTests plus the TV picture of the AirPlay
# second screen, taken from the simulator's external display.
# Usage: scripts/store-shots.sh <simulator-udid> <sample-site-url> <out-dir> [tr|en ...]
set -euo pipefail
SIM=$1; WEB=$2; OUT=$3; shift 3
LANGS=${*:-tr en}
cd "$(dirname "$0")/.."
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" >/dev/null
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
# The second display: AirPlay Screen Mirroring to a 1080p TV.
PORT=$(xcrun simctl io "$SIM" enumerate | awk '/^Port:/{u=""} /UUID:/{u=$2} /Display class: 1/{print u; exit}')
xcrun simctl io "$SIM" screenConfig --display="$PORT" power on
xcrun simctl io "$SIM" screenConfig --display="$PORT" geometry 1920x1080
for LANG_CODE in $LANGS; do
  DEST="$OUT/$LANG_CODE"; MARKS="$OUT/.marks-$LANG_CODE"
  rm -rf "$DEST" "$MARKS" "$OUT/$LANG_CODE.xcresult"; mkdir -p "$DEST" "$MARKS"
  ( while true; do
      for f in "$MARKS"/tv-*; do
        [ -e "$f" ] || continue; case "$f" in *.done) continue;; esac
        [ -e "$f.done" ] && continue
        xcrun simctl io "$SIM" screenshot --display="$PORT" "$DEST/$(basename "$f").png" >/dev/null 2>&1
        touch "$f.done"
      done
      sleep 0.3
    done ) &
  WATCH=$!
  TEST_RUNNER_STORE_WEB="$WEB" TEST_RUNNER_STORE_LANG="$LANG_CODE" TEST_RUNNER_STORE_MARKS="$MARKS" \
    xcodebuild -project LGKumanda.xcodeproj -scheme LGKumanda -destination "id=$SIM" test \
      -only-testing:LGKumandaUITests/ScreenshotTests/testAirPlayScreenshots \
      -only-testing:LGKumandaUITests/ScreenshotTests/testAppStoreScreenshots \
      -resultBundlePath "$OUT/$LANG_CODE.xcresult" -quiet || { kill $WATCH; exit 1; }
  kill $WATCH
  xcrun xcresulttool export attachments --path "$OUT/$LANG_CODE.xcresult" --output-path "$DEST/raw" >/dev/null
  # Name each phone capture after its attachment.
  python3 - "$DEST/raw" "$DEST" <<'PY'
import json, shutil, sys, os
raw, dest = sys.argv[1], sys.argv[2]
for test in json.load(open(os.path.join(raw, "manifest.json"))):
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName", "").split("_")[0]
        shutil.copy(os.path.join(raw, a["exportedFileName"]), os.path.join(dest, name + ".png"))
PY
  rm -rf "$DEST/raw" "$MARKS"
done
xcrun simctl status_bar "$SIM" clear
ls -R "$OUT"
