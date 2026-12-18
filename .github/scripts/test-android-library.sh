#!/usr/bin/env bash
set -euo pipefail

export EVIDENCE="$RUNNER_TEMP/poliplay-evidence"
mkdir -p "$EVIDENCE"
image='system-images;android-36;google_apis;x86_64'
tools="$ANDROID_HOME/cmdline-tools/latest/bin"
"$tools/sdkmanager" --sdk_root="$ANDROID_HOME" emulator "$image"
"$tools/avdmanager" create avd --name PoliPlayApi36 --package "$image" --device pixel_7 <<< no
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"

accel=off
if [[ -c /dev/kvm ]]; then
  sudo chown "$(id -u)" /dev/kvm
  if emulator -accel-check > "$EVIDENCE/acceleration.txt" 2>&1; then accel=on; fi
fi
echo "Emulator acceleration: $accel" >> "$GITHUB_STEP_SUMMARY"
emulator -avd PoliPlayApi36 -accel "$accel" -no-window -no-audio -no-snapshot \
  -no-boot-anim -gpu swiftshader_indirect -memory 3072 > "$EVIDENCE/emulator.log" 2>&1 &
emulator_pid=$!
trap 'kill "$emulator_pid" 2>/dev/null || true' EXIT
for attempt in {1..150}; do
  if [[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]; then break; fi
  if ! kill -0 "$emulator_pid" 2>/dev/null; then
    echo "::error::Android emulator exited during boot."
    tail -n 30 "$EVIDENCE/emulator.log"
    exit 1
  fi
  sleep 3
done
if [[ "$(adb shell getprop sys.boot_completed | tr -d '\r')" != 1 ]]; then
  echo "::error::Android 16 did not finish booting."
  exit 1
fi
adb shell input keyevent 82
adb shell wm size 720x1280
adb shell wm density 280
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb install build/app/outputs/flutter-apk/app-debug.apk
python3 .github/scripts/android-library-smoke.py
