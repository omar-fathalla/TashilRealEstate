#!/usr/bin/env bash
# TAQ-545: check that an iOS build is the prod app and carries no test tooling.
#   tool/verify_ios_prod_app.sh path/to/Runner.app|Runner.xcarchive|app.ipa [plugin ...]
# Extra arguments are more plugin names that must not be in the app. Prints names and ids, never keys.
# Uses no Xcode tools, so test/taq_545_ios_prod_build_test.dart also runs it in CI on Linux.
set -euo pipefail
INPUT="${1:?usage: verify_ios_prod_app.sh APP|XCARCHIVE|IPA [plugin ...]}"
shift
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

case "$INPUT" in
  *.app) APP="$INPUT" ;;
  *.xcarchive) APP="$INPUT/Products/Applications/Runner.app" ;;
  *.ipa) unzip -q "$INPUT" -d "$tmp"; APP="$tmp/Payload/Runner.app" ;;
  *) echo "Not a .app, .xcarchive or .ipa: $INPUT" >&2; exit 2 ;;
esac
[ -d "$APP" ] || { echo "No app at $APP" >&2; exit 1; }

python3 - "$APP" "$@" <<'PY'
import os, plistlib, sys

app, extra = sys.argv[1], sys.argv[2:]
BUNDLE, PROJECT = "com.tashil.realestate", "tashil-proptech-os"
# patrol and the socket library it brings, Flutter's own test plugin, and Apple's test frameworks.
TEST_TOOLS = ["patrol", "CocoaAsyncSocket", "integration_test", "XCTest", "XCUIAutomation"] + extra
failures = []

def plist(name):
    path = os.path.join(app, name)
    if not os.path.isfile(path):
        failures.append(name + " is missing")
        return {}
    with open(path, "rb") as f:
        return plistlib.load(f)

def expect(what, actual, wanted):
    print(f"{what}: {actual}")
    if actual != wanted:
        failures.append(f"{what} is not {wanted}")

expect("bundle id", plist("Info.plist").get("CFBundleIdentifier"), BUNDLE)
google = plist("GoogleService-Info.plist")
expect("Firebase project", google.get("PROJECT_ID"), PROJECT)
expect("Firebase bundle id", google.get("BUNDLE_ID"), BUNDLE)

tools = {t.lower() for t in TEST_TOOLS}
for root, dirs, files in os.walk(app):
    for name in dirs + files:
        # Bundles are named after the pod: patrol.framework, patrol_Privacy.bundle, patrol_patrol.bundle.
        stem = os.path.splitext(name)[0].lower()
        if any(stem == t or stem.startswith(t + "_") for t in tools):
            failures.append("test tool in the app: " + os.path.relpath(os.path.join(root, name), app))

# Statically linked or still registered: the class name and the load path are in the main binary.
binary = os.path.join(app, "Runner")
if os.path.isfile(binary):
    with open(binary, "rb") as f:
        data = f.read()
    for needle in ["PatrolPlugin", "PatrolServer"] + [f"{t}.framework" for t in TEST_TOOLS]:
        if needle.encode() in data:
            failures.append("the Runner binary refers to " + needle)
else:
    failures.append("the Runner binary is missing")

for failure in failures:
    print("FAIL: " + failure, file=sys.stderr)
sys.exit(1 if failures else 0)
PY
echo "OK: $INPUT is the prod app without test tools"
