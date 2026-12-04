#!/usr/bin/env bash
# Real screenshots of «Мая Біблія» for visual acceptance.
#
#   scripts/bible_personal_capture.sh ios <simulator-udid> <pass> [out-dir]
#   scripts/bible_personal_capture.sh android <adb-serial> <pass> [out-dir]
#
# pass: main | dark | large | narrow (see the integration test). Text size and
# device width come from the device itself: set them before the run, e.g.
#   xcrun simctl ui <udid> content_size accessibility-large   # ≈ 200 % (iOS)
#   adb -s <serial> shell settings put system font_scale 2.0  # 200 % (Android)
#
# Runs integration_test/bible_personal_screens_test.dart and captures the
# device screen (status bar and navigation included, nothing retouched) at
# every state the test reaches (scripts/bible_personal_capture_server.py). The test clears the personal
# Bible data and verse highlights of the TEST DEVICE and adds a fictional
# fixture; do not point it at a phone with real saves.
set -uo pipefail

PLATFORM="${1:?ios|android}"
DEVICE="${2:?device id}"
PASS="${3:-main}"
OUT="${4:-audit-evidence/bible-personal-v1/$PLATFORM}"
FLUTTER="${FLUTTER:-flutter}"
export ADB="${ADB:-adb}"
TEST="integration_test/bible_personal_screens_test.dart"

mkdir -p "$OUT/logs"
LOG="$OUT/logs/$PASS.log"
: >"$LOG"

# The test asks a local server for each frame and waits until it is saved
# (iOS Simulator reaches the Mac at localhost, the Android emulator at
# 10.0.2.2).
case "$PLATFORM" in
  ios) HOST=localhost ;;
  android) HOST=10.0.2.2 ;;
esac
python3 "$(dirname "$0")/bible_personal_capture_server.py" \
  "$PLATFORM" "$DEVICE" "$OUT" &
SERVER=$!
trap 'kill $SERVER 2>/dev/null' EXIT
sleep 1

"$FLUTTER" test "$TEST" -d "$DEVICE" --dart-define=BP_PASS="$PASS" \
  --dart-define=BP_HOST="$HOST:${BP_PORT:-8765}" >"$LOG" 2>&1
STATUS=$?
grep -E "All tests passed|Some tests failed|EXCEPTION" "$LOG" | sed 's/^/[capture] /'
exit "$STATUS"
