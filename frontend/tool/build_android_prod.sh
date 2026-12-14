#!/usr/bin/env bash
# TAQ-499: build the Play upload (signed AAB) for the store app ae.tashilaqar.app in tashil-proptech-os.
#
#   tool/build_android_prod.sh           # release AAB, signed with the upload key in android/key.properties
#
# 1. Needs android/key.properties (gitignored) pointing at the upload keystore. Never commit either.
# 2. Fetches the prod config for ae.tashilaqar.app with the Firebase CLI (read-only) into
#    android/app/src/prod/google-services.json (gitignored). SKIP_FETCH=1 reuses a file already there.
# 3. Refuses a config that is not tashil-proptech-os / ae.tashilaqar.app or that names the dev project.
# 4. Builds the prod flavor. The app's Android API key goes to Flutter through a temporary
#    --dart-define-from-file (deleted on exit), not on this script's command line. The Flutter tool still
#    forwards defines to Gradle as an encoded property. The key is a public client key, never printed
#    or committed.
# 5. Prints the AAB path, size and sha256. Never install this build on a device.
set -euo pipefail
cd "$(dirname "$0")/.."

FLUTTER="${FLUTTER:-flutter}"
FIREBASE="${FIREBASE:-firebase}"
PROJECT="tashil-proptech-os"
APP_ID="1:534001947779:android:6ae6cd3ce53bcb8e7ff7b6"
PACKAGE="ae.tashilaqar.app"
CONFIG="android/app/src/prod/google-services.json"

DEFINES=""
cleanup() { rm -f "$CONFIG.tmp" "${DEFINES:-}"; }
trap cleanup EXIT

[ -f android/key.properties ] || { echo "TAQ-499: android/key.properties is missing (upload keystore)." >&2; exit 2; }
for arg in "$@"; do
  case "$arg" in
    --flavor*|--dart-define=FIREBASE_ENV*|--debug|--profile) echo "build_android_prod.sh builds --flavor prod --release itself." >&2; exit 2 ;;
  esac
done

if [ "${SKIP_FETCH:-0}" != "1" ] || [ ! -f "$CONFIG" ]; then
  mkdir -p "$(dirname "$CONFIG")"
  "$FIREBASE" apps:sdkconfig ANDROID "$APP_ID" --project "$PROJECT" --out "$CONFIG.tmp" >/dev/null
  mv "$CONFIG.tmp" "$CONFIG"
fi

DEFINES="$(mktemp)"
python3 - "$CONFIG" "$PROJECT" "$PACKAGE" "$DEFINES" <<'PY'
import json, sys
path, project, package, out = sys.argv[1:5]
text = open(path, encoding="utf-8").read()
data = json.loads(text)
if data["project_info"]["project_id"] != project:
    sys.exit(path + ": project_id is not " + project)
if "tashil-aqar-dev" in text:
    sys.exit(path + ": mentions the dev Firebase project")
clients = [c for c in data["client"] if c["client_info"]["android_client_info"]["package_name"] == package]
if len(clients) != 1 or not clients[0].get("api_key"):
    sys.exit(path + ": no single client with an API key for " + package)
with open(out, "w", encoding="utf-8") as f:
    json.dump({"PROD_FIREBASE_ANDROID_API_KEY": clients[0]["api_key"][0]["current_key"]}, f)
PY

"$FLUTTER" build appbundle --flavor prod --release "$@" \
  --dart-define=FIREBASE_ENV=prod \
  --dart-define-from-file="$DEFINES"

AAB="build/app/outputs/bundle/prodRelease/app-prod-release.aab"
[ -f "$AAB" ] || { echo "AAB not found at $AAB" >&2; exit 1; }
echo "AAB: $AAB"
echo "size: $(wc -c < "$AAB") bytes"
if command -v sha256sum >/dev/null 2>&1; then sha256sum "$AAB"; else shasum -a 256 "$AAB"; fi
