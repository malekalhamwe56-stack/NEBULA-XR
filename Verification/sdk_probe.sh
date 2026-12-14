#!/bin/sh
# Prints the few SDK declaration lines needed to call newer APIs correctly.
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
headers="$sdk/System/Library/Frameworks/VideoToolbox.framework/Headers"
echo "=== headers"
ls "$headers" | grep -iE "frame|processor" | tr '\n' ' '
echo
for f in "$headers"/VTFrameProcessor*LowLatency*.h "$headers"/VTFrameProcessor*TemporalNoise*.h "$headers"/VTFrameProcessor.h "$headers"/VTFrameProcessorFrame.h; do
    [ -f "$f" ] || continue
    echo "=== ${f##*/}"
    grep -hE "@interface|@protocol|^[-+] ?\(|^@property|NS_SWIFT_NAME|NS_REFINED_FOR_SWIFT|^[[:space:]]+[a-zA-Z]+:\(" "$f" |
        sed -E 's/ *NS_DESIGNATED_INITIALIZER//; s/ *API_(UN)?AVAILABLE\(.*\)//' | head -60
done
echo "=== swift overlay"
for f in $(find "$sdk/System/Library/Frameworks/VideoToolbox.framework" "$sdk/usr/lib/swift" -name "arm64e-apple-ios.swiftinterface" -path "*VideoToolbox*" 2>/dev/null | head -3); do
    echo "--- $f"
    awk '/^extension VideoToolbox::(VTLowLatency|VTTemporalNoise|VTFrameProcessor)/ { on = 1 }
         on { print } /^}/ { on = 0 }' "$f" |
        grep -vE "^ *(get|set|_modify|yield|\{|\}|@inline|@usableFromInline)" |
        sed -E 's/(Swift|VideoToolbox|_Concurrency|CoreMedia|CoreVideo|Foundation|Metal):://g' | head -150
done
echo "=== MTAudioProcessingTap"
grep -A6 -E "^MTAudioProcessingTapCreate" "$sdk/System/Library/Frameworks/MediaToolbox.framework/Headers/MTAudioProcessingTap.h" | head -12
