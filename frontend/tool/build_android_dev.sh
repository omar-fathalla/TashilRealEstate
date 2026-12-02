#!/usr/bin/env bash
# TAQ-252: build the Android app for the dev Firebase project (tashil-aqar-dev) only.
#
#   tool/build_android_dev.sh            # debug APK (default)
#   tool/build_android_dev.sh --release  # release-mode APK, still signed with the debug key
#
# 1. Fetches the dev Android config (app com.tashil.aqar.dev in tashil-aqar-dev) with the Firebase
#    CLI into android/app/src/dev/google-services.json (gitignored). SKIP_FETCH=1 reuses a file
#    already there. Needs a Firebase CLI login with access to tashil-aqar-dev; no gcloud change.
# 2. Refuses a config that is not tashil-aqar-dev / com.tashil.aqar.dev or that names prod.
# 3. Builds the `dev` flavor with FIREBASE_ENV=dev and the dev Android API key as a define (the key
#    is never printed or committed).
# 4. Runs tool/verify_android_dev_apk.sh on the result.
#
# FLUTTER and FIREBASE override the tool paths. Never use this for prod or Play uploads.
set -euo pipefail
cd "$(dirname "$0")/.."

FLUTTER="${FLUTTER:-flutter}"
FIREBASE="${FIREBASE:-firebase}"
PROJECT="tashil-aqar-dev"
APP_ID="1:169661829655:android:03dad92a24d52b2a4c4252"
PACKAGE="com.tashil.aqar.dev"
CONFIG="android/app/src/dev/google-services.json"

mode="debug"
for arg in "$@"; do
  case "$arg" in
    --release) mode="release" ;;
    --profile) mode="profile" ;;
    --debug) mode="debug" ;;
    --flavor*|--dart-define=FIREBASE_ENV*) echo "build_android_dev.sh sets --flavor dev and FIREBASE_ENV=dev itself." >&2; exit 2 ;;
  esac
done
[ "$#" -gt 0 ] || set -- --debug

if [ "${SKIP_FETCH:-0}" != "1" ] || [ ! -f "$CONFIG" ]; then
  mkdir -p "$(dirname "$CONFIG")"
  "$FIREBASE" apps:sdkconfig ANDROID "$APP_ID" --project "$PROJECT" --out "$CONFIG.tmp" >/dev/null
  mv "$CONFIG.tmp" "$CONFIG"
fi

KEY=$(python3 - "$CONFIG" "$PROJECT" "$PACKAGE" <<'PY'
import json, sys
path, project, package = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
data = json.loads(text)
if data["project_info"]["project_id"] != project:
    sys.exit(f"{path}: project_id is not {project}")
if "tashil-proptech-os" in text:
    sys.exit(f"{path}: mentions the prod Firebase project")
clients = [c for c in data["client"] if c["client_info"]["android_client_info"]["package_name"] == package]
if len(clients) != 1 or not clients[0].get("api_key"):
    sys.exit(f"{path}: no single client with an API key for {package}")
print(clients[0]["api_key"][0]["current_key"])
PY
)

"$FLUTTER" build apk --flavor dev "$@" \
  --dart-define=FIREBASE_ENV=dev \
  --dart-define=DEV_FIREBASE_ANDROID_API_KEY="$KEY"
unset KEY

APK="build/app/outputs/flutter-apk/app-dev-$mode.apk"
bash tool/verify_android_dev_apk.sh "$APK"
