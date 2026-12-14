#!/bin/sh
# Prints the few SDK declaration lines needed to call newer APIs correctly.
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
headers="$sdk/System/Library/Frameworks/VideoToolbox.framework/Headers"
for name in VTLowLatencySuperResolutionScaler VTLowLatencyFrameInterpolation VTTemporalNoiseFilter; do
    echo "=== $name"
    grep -hE "@interface|^- \(|^\+ \(|^@property|NS_SWIFT_NAME|API_AVAILABLE\(ios" \
        "$headers"/${name}*.h | sed -E 's/ *NS_DESIGNATED_INITIALIZER//; s/ *API_UNAVAILABLE\(.*\)//' | head -45
done
