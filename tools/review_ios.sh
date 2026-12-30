#!/bin/bash
# Run via bash on a Mac without a distribution identity.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Use macOS with Xcode and an iPhone simulator.'
  exit 2
fi
export FLUTTER_SUPPRESS_ANALYTICS=true DART_SUPPRESS_ANALYTICS=true
unset CS_BTC_PASS CS_BTC_FILE CS_DIRECT_CERT_SHA256 CS_SANDBOX_HOST CS_SANDBOX_TOKEN CS_TEST_PUBLISHABLE
python3 -IB tools/check_ios.py
cd ios-wallet
python3 -IB tools/verify_ios_payments.py
flutter --no-version-check --version --machine | python3 -IB -c '
import json,sys
if json.load(sys.stdin)["frameworkRevision"] != "2c9eb20739dfec95e2c74bd3dfa4601b0a8a36aa":
    raise SystemExit("Use Flutter 3.41.5")
'
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
flutter --no-version-check precache --ios
flutter --no-version-check pub get --enforce-lockfile
# A generic simulator build asks Flutter 3.41.5 to verify two CPU slices
# together. Xcode 27 can reject that even when both are present (Flutter #188461).
# Configure Flutter first and let the native test build compile Runner for
# one concrete simulator. Scope the architecture settings to this command.
sim_arch="$(uname -m)"
if [[ "$sim_arch" == x86_64 && "$(sysctl -n sysctl.proc_translated 2>/dev/null || true)" == 1 ]]; then
  sim_arch=arm64
fi
case "$sim_arch" in
  arm64|x86_64) ;;
  *) echo "Unsupported simulator architecture: $sim_arch" >&2; exit 1 ;;
esac

device="$(xcrun simctl list devices available -j | python3 -IB -c '
import json, re, sys
choices = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    match = re.search(r"[.]iOS-(\d+(?:-\d+)*)$", runtime)
    if not match:
        continue
    version = tuple(map(int, match.group(1).split("-")))
    if version < (15,):
        continue
    for item in devices:
        model = item.get("deviceTypeIdentifier", "").split(".")[-1] or item["name"]
        if model.startswith("iPhone") and item.get("isAvailable", True):
            choices.append((item.get("state") == "Booted", version, item["udid"], item["name"]))
if choices:
    _, version, udid, name = max(choices)
    print("Using", name, "with iOS", ".".join(map(str, version)), file=sys.stderr)
    print(udid)
')"
if [[ -z "$device" ]]; then
  echo 'Add an iPhone simulator with iOS 15 or later in Xcode, then run bash tools/review_ios.sh again.' >&2
  exit 1
fi
echo "CoinSnug 12.8.45 • Building and testing the iPhone simulator ($sim_arch)."
flutter --no-version-check build ios --simulator --debug --config-only --no-pub
mkdir -p build/review
report="$(mktemp -d "$PWD/build/review/xcode.XXXXXXXX")/RunnerTests.xcresult"
xcodebuild test -workspace ios/Runner.xcworkspace -scheme Runner \
  -configuration Debug -sdk iphonesimulator -destination "platform=iOS Simulator,id=$device" \
  "ARCHS=$sim_arch" ONLY_ACTIVE_ARCH=YES \
  -resultBundlePath "$report" \
  -parallel-testing-enabled NO -only-testing:RunnerTests
xcrun xcresulttool get test-results summary --path "$report" | python3 -IB ../tools/check_ios.py --test-summary
echo 'Simulator tests passed. Checking the unsigned iPhone build.'
flutter --no-version-check build ios --release --no-codesign --no-pub
test -f build/ios/iphoneos/Runner.app/Runner
python3 -IB -c '
import plistlib
with open("build/ios/iphoneos/Runner.app/Info.plist", "rb") as f:
    info = plistlib.load(f)
if (info.get("CFBundleShortVersionString"), str(info.get("CFBundleVersion"))) != ("1.0.117", "120"):
    raise SystemExit("Unexpected iPhone build version")
'
echo 'iOS verification complete. This device build is unsigned. No distribution took place.'
cd ..
python3 -IB tools/verify.py
