#!/usr/bin/env bash
# Signs the APK with the local debug key and installs it over adb.
set -euo pipefail

keystore="${ANDROID_KEYSTORE:-$HOME/.android/debug.keystore}"
if [ ! -f "$keystore" ]; then
  keytool -genkeypair -keystore "$keystore" -storepass android -alias androiddebugkey \
    -keypass android -keyalg RSA -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
fi
out=$(mktemp --suffix .apk)
trap 'rm -f "$out"' EXIT
"$APKSIGNER" sign --ks "$keystore" --ks-pass pass:android \
  --out "$out" "$UNSIGNED_APK"
# -d picks the USB phone over network devices like the Shield.
if [ -n "${ANDROID_SERIAL:-}" ]; then adb install -r "$out"; else adb -d install -r "$out"; fi
