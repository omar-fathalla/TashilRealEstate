#!/usr/bin/env bash
# TAQ-252: check that an APK is the dev app and talks only to tashil-aqar-dev.
#   tool/verify_android_dev_apk.sh path/to/app-dev-debug.apk
# Checks the application id (aapt2), the google-services values compiled into resources.arsc (the
# active Android Firebase client) and, for profile/release APKs, the AOT Dart code (libapp.so).
# Prints only project ids, package names and counts, never keys.
set -euo pipefail
APK="${1:?usage: verify_android_dev_apk.sh APK}"
[ -f "$APK" ] || { echo "No APK at $APK" >&2; exit 1; }
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
AAPT2=$(ls -d "$SDK"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)
[ -n "$AAPT2" ] || { echo "aapt2 not found under $SDK/build-tools" >&2; exit 1; }
fail=0
pkg=$("$AAPT2" dump packagename "$APK")
echo "applicationId: $pkg"
[ "$pkg" = "com.tashil.aqar.dev" ] || { echo "FAIL: applicationId is not com.tashil.aqar.dev" >&2; fail=1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
unzip -q -o "$APK" resources.arsc 'lib/*/libapp.so' -d "$tmp" 2>/dev/null || unzip -q -o "$APK" resources.arsc -d "$tmp"
res=$("$AAPT2" dump resources "$APK" | grep -A1 -E 'string/(project_id|gcm_defaultSenderId|google_app_id|google_storage_bucket)' | grep -v '^--' || true)
project=$(echo "$res" | grep -A1 'string/project_id' | tail -1 | sed -E 's/.*"(.*)".*/\1/')
echo "resources project_id: $project"
echo "resources google_app_id: $(echo "$res" | grep -A1 'string/google_app_id' | tail -1 | sed -E 's/.*"(.*)".*/\1/')"
[ "$project" = "tashil-aqar-dev" ] || { echo "FAIL: resources project_id is not tashil-aqar-dev" >&2; fail=1; }
for bad in tashil-proptech-os 534001947779; do
  n=$(LC_ALL=C grep -c -a "$bad" "$tmp/resources.arsc" || true)
  echo "resources.arsc mentions of $bad: $n"
  [ "$n" = "0" ] || fail=1
done
# Every storage bucket / database host in the resources must belong to tashil-aqar-dev.
others=$( { LC_ALL=C grep -a -o -E '[a-z0-9-]+\.(firebasestorage\.app|appspot\.com|firebaseio\.com)' "$tmp/resources.arsc" || true; } | { grep -v '^tashil-aqar-dev\.' || true; } | sort -u | wc -l | tr -d ' ')
echo "resources.arsc Firebase hosts of other projects: $others"
[ "$others" = "0" ] || fail=1

for so in "$tmp"/lib/*/libapp.so; do
  [ -f "$so" ] || continue
  dev=$(LC_ALL=C grep -c -a tashil-aqar-dev "$so" || true)
  prod=$(LC_ALL=C grep -c -a tashil-proptech-os "$so" || true)
  echo "${so#$tmp/}: tashil-aqar-dev=$dev tashil-proptech-os=$prod"
  [ "$dev" != "0" ] && [ "$prod" = "0" ] || fail=1
done

if [ "$fail" = "0" ]; then echo "OK: $APK is the dev app on tashil-aqar-dev"; else echo "FAIL: $APK is not a clean dev build" >&2; exit 1; fi
