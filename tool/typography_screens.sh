#!/bin/sh
# Screenshots of tool/typography_screens_smoke.dart from a running Android device.
#   tool/typography_screens.sh <out-dir> [flutter] [adb]
set -eu
out="$1"
flutter="${2:-flutter}"
adb="${3:-adb}"
mkdir -p "$out"
log="$out/run.log"
: >"$log"
"$flutter" run -t tool/typography_screens_smoke.dart -d "$("$adb" get-serialno)" >"$log" 2>&1 &
run=$!
tail -n +1 -f "$log" | while read -r line; do
  case "$line" in
    *"SHOT done"*) break ;;
    *"SHOT "*)
      name=$(printf '%s' "$line" | sed 's/.*SHOT \([^ ]*\).*/\1/')
      "$adb" exec-out screencap -p >"$out/$name.png"
      echo "$line"
      ;;
    *"BUILD FAILED"* | *"Gradle task assembleDebug failed"*) echo "$line"; break ;;
  esac
done
kill "$run" 2>/dev/null || true
