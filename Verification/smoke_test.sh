#!/bin/sh
# Builds for the iOS Simulator, launches the app in English and Arabic, checks it
# stays running and takes a screenshot of each. Usage (macOS): sh smoke_test.sh <dir>
set -e
out="$1"
mkdir -p "$out"
root="$(cd "$(dirname "$0")/.." && pwd)"
bundle=com.malekalhamwe.nebulaxr

udid="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
phones = [d for runtime, ds in json.load(sys.stdin)["devices"].items() if "iOS" in runtime
          for d in ds if d["name"].startswith("iPhone")]
phones.sort(key=lambda d: "Pro Max" not in d["name"])
print(phones[0]["udid"])
')"
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null

xcodebuild build -project "$root/NebulaXR.xcodeproj" -scheme NebulaXR -configuration Debug \
    -destination "id=$udid" -derivedDataPath "$out/dd" CODE_SIGNING_ALLOWED=NO > "$out/sim-build.log" 2>&1 || {
    grep -E "error:" "$out/sim-build.log" | sort -u | head -30 | sed 's/^/::error::/'
    exit 1
}
xcrun simctl install "$udid" "$out/dd/Build/Products/Debug-iphonesimulator/NebulaXR.app"

for shot in en:home ar:home ar:cinema ar:picture ar:tools; do
    lang="${shot%%:*}"
    tab="${shot##*:}"
    pid="$(xcrun simctl launch --terminate-running-process "$udid" "$bundle" \
        -AppleLanguages "($lang)" -AppleLocale "$lang" -tab "$tab" | awk '{print $NF}')"
    sleep 10
    if ! kill -0 "$pid" 2>/dev/null; then
        echo "::error::The app stopped after launch ($tab, $lang)"
        xcrun simctl spawn "$udid" log show --last 1m --predicate 'process == "NebulaXR"' | tail -40
        exit 1
    fi
    xcrun simctl io "$udid" screenshot "$out/$tab-$lang.png" >/dev/null
    echo "::notice::Launched and still running after 10 s ($tab, $lang)"
done
rm -rf "$out/dd"
