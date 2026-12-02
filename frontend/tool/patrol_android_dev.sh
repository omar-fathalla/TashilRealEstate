#!/usr/bin/env bash
# TAQ-252: run the Patrol tests in patrol_test/ on a connected Android emulator against the dev app
# (com.tashil.aqar.dev, tashil-aqar-dev). Extra arguments go to `patrol test`, e.g.
#   tool/patrol_android_dev.sh -t patrol_test/firebase_dev_smoke_test.dart --device emulator-5554
# Needs patrol_cli (`dart pub global activate patrol_cli`). Fetches the dev config like
# tool/build_android_dev.sh (SKIP_FETCH=1 reuses it). The API key is passed as a define, never printed.
set -euo pipefail
cd "$(dirname "$0")/.."
PATROL="${PATROL:-patrol}"
FIREBASE="${FIREBASE:-firebase}"
CONFIG="android/app/src/dev/google-services.json"
if [ "${SKIP_FETCH:-0}" != "1" ] || [ ! -f "$CONFIG" ]; then
  mkdir -p "$(dirname "$CONFIG")"
  "$FIREBASE" apps:sdkconfig ANDROID "1:169661829655:android:03dad92a24d52b2a4c4252" \
    --project tashil-aqar-dev --out "$CONFIG.tmp" >/dev/null
  mv "$CONFIG.tmp" "$CONFIG"
fi
KEY=$(python3 - "$CONFIG" <<'PY'
import json, sys
text = open(sys.argv[1], encoding="utf-8").read()
data = json.loads(text)
if data["project_info"]["project_id"] != "tashil-aqar-dev" or "tashil-proptech-os" in text:
    sys.exit("dev google-services.json is not the tashil-aqar-dev config")
c = [c for c in data["client"] if c["client_info"]["android_client_info"]["package_name"] == "com.tashil.aqar.dev"]
print(c[0]["api_key"][0]["current_key"])
PY
)
"$PATROL" test --flavor dev \
  --dart-define=FIREBASE_ENV=dev \
  --dart-define=DEV_FIREBASE_ANDROID_API_KEY="$KEY" "$@"
