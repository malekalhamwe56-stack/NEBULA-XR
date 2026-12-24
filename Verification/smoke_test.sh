#!/bin/sh
# Builds for the iOS Simulator, launches the app in English and Arabic, checks it
# stays running and takes a screenshot of each. Usage (macOS): sh smoke_test.sh <dir>
set -e
now=start
trap 'code=$?; [ $code = 0 ] || echo "::error::Stopped (code $code) at: $now"' EXIT
# Simulator tools sometimes hang on shared build machines, so every call has a time limit.
limit() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
step() { now="$1";  echo "::notice::$(date +%H:%M:%S) $1"; }
out="$1"
mkdir -p "$out"
root="$(cd "$(dirname "$0")/.." && pwd)"
bundle=com.malekalhamwe.nebulaxr

step "Looking for a Simulator"
udid="$(limit 180 xcrun simctl list devices available -j | python3 -c '
import json, sys
phones = [d for runtime, ds in json.load(sys.stdin)["devices"].items() if "iOS" in runtime
          for d in ds if d["name"].startswith("iPhone")]
phones.sort(key=lambda d: "Pro Max" not in d["name"])
print(phones[0]["udid"])
')"

step "Building for the Simulator"
limit 1200 xcodebuild build -project "$root/NebulaXR.xcodeproj" -scheme NebulaXR -configuration Debug \
    -destination "id=$udid" -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO > "$out/sim-build.log" 2>&1 || {
    grep -E "error:" "$out/sim-build.log" | sort -u | head -30 | sed 's/^/::error::/'
    tail -4 "$out/sim-build.log" | cut -c1-300 | sed 's/^/::error::/'
    exit 1
}
step "Starting the Simulator"
limit 120 xcrun simctl boot "$udid" 2>/dev/null || true
limit 420 xcrun simctl bootstatus "$udid" -b >/dev/null
step "Installing"
limit 600 xcrun simctl install "$udid" "$out/dd/Build/Products/Debug-iphonesimulator/NebulaXR.app"

for shot in en:home ar:home ar:cinema ar:picture ar:tools en:space ar:space; do
    lang="${shot%%:*}"
    tab="${shot##*:}"
    pid="$(limit 400 xcrun simctl launch --terminate-running-process "$udid" "$bundle" \
        -AppleLanguages "($lang)" -AppleLocale "$lang" -tab "$tab" | awk '{print $NF}')"
    sleep 10
    if ! kill -0 "$pid" 2>/dev/null; then
        echo "::error::The app stopped after launch ($tab, $lang)"
        sleep 15   # the crash report is written a little later
        python3 "$root/Verification/crash_summary.py" || true
        limit 60 xcrun simctl spawn "$udid" log show --last 1m --predicate 'process == "NebulaXR"' | tail -40
        exit 1
    fi
    limit 180 xcrun simctl io "$udid" screenshot "$out/$tab-$lang.png" >/dev/null
    echo "::notice::Launched and still running after 10 s ($tab, $lang)"
done
rm -rf "$out/dd"
