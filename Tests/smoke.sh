#!/bin/bash
# Starts the iPhone app in a simulator on the build machine and checks that it is still running
# after 15 seconds (so a build that crashes on launch never goes to TestFlight).
# Run by Tests/Logic/main.swift during the Build check. Prints "SMOKE: ..." lines; never fails the run.
set -u
cd "$(dirname "$0")/.." || exit 0
OUT="${RUNNER_TEMP:-/tmp}/smoke"
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
phones = [d for runtime, ds in sorted(devices.items()) if "iOS" in runtime for d in ds if d["name"].startswith("iPhone")]
print(phones[-1]["udid"] if phones else "")')
if [ -z "$UDID" ]; then echo "SMOKE: no iPhone simulator on this machine, launch not checked"; exit 0; fi
echo "SMOKE: simulator $(xcrun simctl list devices available | grep "$UDID" | sed -E 's/^ +//')"
if ! xcodebuild -project SkinSkedule.xcodeproj -scheme SkinSkedule -configuration Debug \
    -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$OUT" build > smoke-build.log 2>&1; then
  echo "SMOKE: simulator build FAILED"; grep -E ': error: ' smoke-build.log | sort -u | head -20; tail -20 smoke-build.log; exit 0
fi
APP=$(find "$OUT/Build/Products" -maxdepth 2 -name 'SkinSkedule.app' | head -1)
if [ -z "$APP" ]; then echo "SMOKE: built app not found"; exit 0; fi
xcrun simctl boot "$UDID" > /dev/null 2>&1
xcrun simctl bootstatus "$UDID" -b > /dev/null 2>&1
if ! xcrun simctl install "$UDID" "$APP"; then echo "SMOKE: install FAILED"; exit 0; fi
before=$(ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -c SkinSkedule || true)
if ! xcrun simctl launch "$UDID" com.lightwave.skinskedule; then echo "SMOKE: launch FAILED"; exit 0; fi
sleep 15
after=$(ls ~/Library/Logs/DiagnosticReports 2>/dev/null | grep -c SkinSkedule || true)
if xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep -q com.lightwave.skinskedule; then
  echo "SMOKE: app still running 15 s after launch (crash reports before $before, after $after)"
else
  echo "SMOKE: app NOT running 15 s after launch (crash reports before $before, after $after)"
fi
xcrun simctl shutdown "$UDID" > /dev/null 2>&1
exit 0
