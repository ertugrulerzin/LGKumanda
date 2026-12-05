#!/bin/bash
# App preview: records the phone and the TV (AirPlay second screen) while ScreenshotTests/testDemoVideo
# runs, then puts both into the store frame (scripts/store-art.swift --template).
# Usage: scripts/store-video.sh <simulator-udid> <sample-site-url> <out-dir> <tr|en>
set -euo pipefail
SIM=$1; WEB=$2; OUT=$3; LANG_CODE=$4
cd "$(dirname "$0")/.."
mkdir -p "$OUT"
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" >/dev/null
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
PORT=$(xcrun simctl io "$SIM" enumerate | awk '/^Port:/{u=""} /UUID:/{u=$2} /Display class: 1/{print u; exit}')
xcrun simctl io "$SIM" screenConfig --display="$PORT" power on
xcrun simctl io "$SIM" screenConfig --display="$PORT" geometry 1920x1080
swift scripts/store-art.swift --template "$LANG_CODE" "$OUT" >/dev/null
# Build first so the recording holds only the run.
xcodebuild -project LGKumanda.xcodeproj -scheme LGKumanda -destination "id=$SIM" build-for-testing -quiet
PHONE=$(xcrun simctl io "$SIM" enumerate | awk '/^Port:/{u=""} /UUID:/{u=$2} /Display class: 0/{print u; exit}')
# The simulator records one display at a time: the walk-through runs once per display.
for PASS in phone tv; do
  DISPLAY_ID=$([ $PASS = phone ] && echo "$PHONE" || echo "$PORT")
  rm -f "$OUT/$PASS-$LANG_CODE.mov"
  xcrun simctl terminate "$SIM" com.ertugrul.LGKumanda 2>/dev/null || true
  MARKS="$OUT/.marks"; rm -rf "$MARKS"; mkdir -p "$MARKS"
  xcrun simctl io "$SIM" recordVideo --codec=h264 --display="$DISPLAY_ID" --force "$OUT/$PASS-$LANG_CODE.mov" 2>"$OUT/rec.log" & REC=$!
  until grep -q "Recording started" "$OUT/rec.log" 2>/dev/null; do sleep 0.1; done
  RECORD_START=$(python3 -c 'import time; print(time.time())')
  # The test leaves a "start" mark when the page is on screen; note when, relative to the recording.
  ( until [ -e "$MARKS/start" ]; do sleep 0.05; done
    python3 -c "import time; print(time.time() - $RECORD_START)" > "$OUT/$PASS-$LANG_CODE.offset"
    touch "$MARKS/start.done" ) & WATCH=$!
  TEST_RUNNER_STORE_WEB="$WEB" TEST_RUNNER_STORE_LANG="$LANG_CODE" TEST_RUNNER_STORE_MARKS="$MARKS" \
    xcodebuild -project LGKumanda.xcodeproj -scheme LGKumanda -destination "id=$SIM" test-without-building \
      -only-testing:LGKumandaUITests/ScreenshotTests/testDemoVideo -quiet >/dev/null 2>&1 || true
  kill -INT $REC; wait $REC || true
  kill $WATCH 2>/dev/null || true
done
xcrun simctl status_bar "$SIM" clear
ls -la "$OUT"
# Each pass is cut from its own "start" mark, so the phone and the TV line up.
PO=$(cat "$OUT/phone-$LANG_CODE.offset"); TO=$(cat "$OUT/tv-$LANG_CODE.offset")
ffmpeg -loglevel error -y -i "$OUT/phone-$LANG_CODE.mov" -i "$OUT/tv-$LANG_CODE.mov" \
  -loop 1 -t 24 -i "$OUT/template-$LANG_CODE.png" -f lavfi -t 24 -i "anullsrc=r=44100:cl=stereo" \
  -filter_complex "color=black:s=1320x2868:r=30:d=24[bg];[1:v]trim=start=$TO:duration=24,setpts=PTS-STARTPTS,fps=30,scale=1160:653,setsar=1[tv];[0:v]trim=start=$PO:duration=24,setpts=PTS-STARTPTS,fps=30,scale=690:1500,setsar=1[ph];[bg][tv]overlay=80:578:eof_action=repeat[a];[a][ph]overlay=315:1384:eof_action=repeat[b];[b][2:v]overlay=0:0,scale=886:1925,crop=886:1920:0:0,setsar=1,format=yuv420p[v]" \
  -map "[v]" -map 3:a -t 24 -c:v libx264 -profile:v high -level 4.0 -b:v 10M -maxrate 12M -bufsize 20M -r 30 \
  -c:a aac -b:a 256k -ar 44100 -movflags +faststart "$OUT/preview-$LANG_CODE.mp4"
echo "$OUT/preview-$LANG_CODE.mp4"
