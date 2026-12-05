#!/usr/bin/env bash
set -euo pipefail

activity="$PACKAGE_ID/com.example.mybrev_flutter.MainActivity"

launch_offline() {
  adb shell am start -W -n "$activity" > "$RUNNER_TEMP/apk-launch.txt"
  cat "$RUNNER_TEMP/apk-launch.txt"
  grep -q '^Status: ok' "$RUNNER_TEMP/apk-launch.txt"
  sleep 5
  adb shell pidof "$PACKAGE_ID"
}

install_time() {
  adb shell dumpsys package "$PACKAGE_ID" | tr -d '\r' | sed -n 's/^ *firstInstallTime=//p'
}

adb shell cmd connectivity airplane-mode enable
adb shell svc wifi disable
adb shell svc data disable
test "$(adb shell settings get global airplane_mode_on | tr -d '\r')" = 1
adb install "$RUNNER_TEMP/reader-rc1.apk"
launch_offline
original_install=$(install_time)
test -n "$original_install"

adb shell am force-stop "$PACKAGE_ID"
adb install -r "$ARTIFACT_APK"
test "$(install_time)" = "$original_install"
adb shell dumpsys package "$PACKAGE_ID" | grep -E "versionCode=$VERSION_CODE([[:space:]]|$)" > /dev/null
launch_offline
adb shell am force-stop "$PACKAGE_ID"
launch_offline

echo 'Upgraded the upload-signed RC1 without uninstalling it and launched the new APK twice offline on Android API 35.' >> "$GITHUB_STEP_SUMMARY"
