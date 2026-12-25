#!/bin/bash
# Raw App Store captures, one simulator at a time. Usage: scripts/capture_raw.sh iphone|ipad|watch <UDID> ["ko en"]
# Needs a Debug build in build/ (demo data is Debug only).
set -euo pipefail
cd "$(dirname "$0")/.."
kind="$1"; udid="$2"; failed=0
booted_here=0
if ! xcrun simctl list devices booted | grep -q "$udid"; then xcrun simctl boot "$udid"; booted_here=1; fi
xcrun simctl bootstatus "$udid" >/dev/null
if [ "$kind" = watch ]; then
  app=build/Build/Products/Debug-watchsimulator/MendWatch.app; id=com.leeo.mend.watchkitapp
  shots=("01-family|-demo YES" "02-temperature|-demo YES -scene temperature" "03-person|-demo YES -scene person")
else
  app=build/Build/Products/Debug-iphonesimulator/Mend.app; id=com.leeo.mend
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularMode active --cellularBars 4 || true
  shots=("01-prescription|-demo YES -scene prescription" "02-today|-demo YES -tab 0" "03-episode|-demo YES -scene episode"
         "04-history|-demo YES -tab 1" "05-insights|-demo YES -tab 2")
fi
# Waits for a drawn, settled screen: a detailed image, identical twice in a row (max ~25 s).
shoot() {
  local prev="" cur i
  for i in $(seq 1 25); do
    sleep 1
    xcrun simctl io "$udid" screenshot "$1" >/dev/null 2>&1 || continue
    cur=$(python3 - "$1" <<'PY'
import sys, hashlib
from PIL import Image
im = Image.open(sys.argv[1]).convert("L").resize((200, 400))
body = im.crop((0, 40, 200, 385))  # without status bar and home indicator
dark = sum(body.histogram()[:160]) / (200 * 345)
light = sum(body.histogram()[96:]) / (200 * 345)
print(hashlib.md5(im.tobytes()).hexdigest() if min(dark, light) > 0.0015 else "blank")
PY
)
    if [ "$cur" != blank ] && [ "$cur" = "$prev" ]; then echo "ok $1"; return 0; fi
    prev="$cur"
  done
  rm -f "$1"; return 1   # never leave an old or blank image behind
}
for lang in ${3:-ko en}; do
  [ $lang = ko ] && loc=ko_KR || loc=en_US
  out="docs/screenshots/raw/$kind/$lang"; mkdir -p "$out"
  xcrun simctl uninstall "$udid" $id 2>/dev/null || true   # only this app: demo data is seeded per language
  xcrun simctl install "$udid" "$app"
  for s in "${shots[@]}"; do
    name="${s%%|*}"; args="${s#*|}"; rm -f "$out/$name.png"
    xcrun simctl terminate "$udid" $id 2>/dev/null || true
    xcrun simctl launch "$udid" $id $args -AppleLanguages "($lang)" -AppleLocale $loc >/dev/null
    shoot "$out/$name.png" || { echo "FAILED $out/$name.png"; failed=1; }
  done
done
[ $booted_here = 1 ] && xcrun simctl shutdown "$udid"
exit $failed
