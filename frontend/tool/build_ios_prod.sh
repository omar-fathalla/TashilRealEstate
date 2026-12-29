#!/usr/bin/env bash
# TAQ-545: build the iOS store app (prod) without the test plugins.
#
#   tool/build_ios_prod.sh                 # signed archive and .ipa; needs the team's signing on this Mac
#   tool/build_ios_prod.sh --no-codesign   # unsigned archive, to check a build
#
# Flutter leaves dev dependencies out of Android release builds but not out of iOS ones
# (flutter/flutter#163874), so a plain `flutter build ipa` ships patrol, which the Android tests need.
#
# 1. Copies the last commit to a temporary folder, so this checkout is never edited. Refuses
#    uncommitted changes in frontend/, which would silently be left out of the build.
# 2. Removes there every iOS plugin that is only a dev dependency. Stops if lib/ uses one, or if
#    removing it changes the version of any other package or pod.
# 3. Builds, runs tool/verify_ios_prod_app.sh on the result and copies it to build/ios_prod/.
#
# It never uploads anything. The build uses the prod Firebase project: do not run it just to test.
set -euo pipefail
cd "$(dirname "$0")/.."
FRONTEND="$PWD"
FLUTTER="${FLUTTER:-flutter}"
OUT="$FRONTEND/build/ios_prod"

for arg in "$@"; do
  case "$arg" in
    --flavor*|--debug|--profile|--dart-define=FIREBASE_ENV*)
      echo "build_ios_prod.sh builds --flavor prod --release itself." >&2; exit 2 ;;
    --export-options-plist*)
      echo "TAQ-545: export options can upload the build, and this script never uploads." >&2; exit 2 ;;
  esac
done
if [ -n "$(git status --porcelain -- .)" ]; then
  echo "TAQ-545: commit or stash the changes in frontend/ first; the build uses the last commit." >&2
  exit 2
fi

WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
git archive --format=tar HEAD . | tar -x -C "$WORK"
cd "$WORK"

dev_plugins() {
  python3 - <<'PY'
import json
with open(".flutter-plugins-dependencies", encoding="utf-8") as f:
    plugins = json.load(f)["plugins"]["ios"]
print("\n".join(sorted(p["name"] for p in plugins if p.get("dev_dependency"))))
PY
}

# Removing a plugin may drop packages, but every one that stays must keep its locked version.
check_locked() { # what, pattern of a locked line, before, after
  local new
  new=$(comm -13 <(grep -E "$2" "$3" | sort -u) <(grep -E "$2" "$4" | sort -u))
  [ -z "$new" ] || { printf 'TAQ-545: removing the test plugins changed %s:\n%s\n' "$1" "$new" >&2; exit 1; }
}
packages() { awk '/^  [^ ].*:$/ {name=$1} /^    version:/ {print name, $2}' pubspec.lock; }

"$FLUTTER" pub get --enforce-lockfile
PLUGINS="$(dev_plugins)"
packages > packages.before
cp ios/Podfile.lock Podfile.lock.before
for plugin in $PLUGINS; do
  if grep -rq "package:$plugin/" lib; then
    echo "TAQ-545: lib/ imports $plugin, which is only a dev dependency." >&2; exit 1
  fi
  echo "Removing the test plugin $plugin from the build copy"
  "$FLUTTER" pub remove "$plugin"
done
LEFT="$(dev_plugins)"
[ -z "$LEFT" ] || { echo "TAQ-545: dev-only plugins are still in the build: $LEFT" >&2; exit 1; }
packages > packages.after
check_locked "package versions" . packages.before packages.after

"$FLUTTER" build ipa --flavor prod --release "$@" --dart-define=FIREBASE_ENV=prod
check_locked "pod versions" '^  - [^ ]+ \([0-9]' Podfile.lock.before ios/Podfile.lock

ARCHIVE="build/ios/archive/Runner.xcarchive"
[ -d "$ARCHIVE" ] || { echo "Archive not found at $ARCHIVE" >&2; exit 1; }
# shellcheck disable=SC2086 # one argument per plugin name
tool/verify_ios_prod_app.sh "$ARCHIVE" $PLUGINS
for ipa in build/ios/ipa/*.ipa; do
  [ -f "$ipa" ] || continue
  # shellcheck disable=SC2086
  tool/verify_ios_prod_app.sh "$ipa" $PLUGINS
done

# Only this script writes to OUT, and only a build that passed the checks gets there.
rm -rf "$OUT"
mkdir -p "$OUT"
mv "$ARCHIVE" "$OUT/"
for ipa in build/ios/ipa/*.ipa; do
  [ ! -f "$ipa" ] || mv "$ipa" "$OUT/"
done
echo "Built $(git -C "$FRONTEND" rev-parse HEAD) into $OUT:"
ls "$OUT"
