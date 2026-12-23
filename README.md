# NEBULA XR

An independent iPhone companion app for XR glasses (developed for VITURE The Beast with iPhone 16 Pro Max). SwiftUI and Metal, English and Arabic.

It has not yet been tested on a physical iPhone or on the glasses. See [the feature matrix](docs/FEATURE_MATRIX.md) for what exists and its limits.

## What is in this build

- App grid and multi-window browser on the glasses, with the iPhone as trackpad and keyboard, ad blocking and workspaces
- Cinema for your own IPTV subscription (Xtream account or M3U link): channels, films, series, favourites and progress. Your own video files are under Tools
- Super resolution: every frame is enlarged to the display's resolution on the GPU (WebGL 2 in web pages, MetalFX in the cinema) and sharpened; the app shows the measured sizes
- Picture: colour and tone sliders, RGB curves, hue bands, colour wheels, .cube LUTs, clarity, deblocking, face detail, film grain, halation, vignette, profiles, A/B comparison
- Screen: size, position, aspect and custom ratios, curve, ambient glow; theatre rooms (cinema, stars, sunset, deep space, sea); 3D side-by-side and top-and-bottom; 360° and 180° video; 2D-to-3D with an on-device depth model
- Enhanced copy with Apple's VideoToolbox: temporal noise reduction, doubled frame rate, 2× super resolution
- Smart features on the iPhone: auto director with scene detection, subtitles from speech, translation and voice-over, an assistant (Arabic and English commands), live translator, visual memory search, stabiliser
- Sound: clearer dialogue, night mode, width, bass and treble; system spatial audio
- Control: hand gestures from the front camera, game controllers, watch together nearby, status line and eye rest reminders on the glasses

## TestFlight

Every push to `main` builds, tests and uploads; `dev` builds and tests only on GitHub Actions. To upload to TestFlight:

1. In **Settings → Secrets and variables → Actions**, add `ASC_KEY_P8` (the whole App Store Connect API key file), `ASC_ISSUER_ID` and `APPLE_TEAM_ID`. Add `ASC_KEY_ID` if the key is not the one in the workflow.
2. In App Store Connect, create an app with bundle ID `com.malekalhamwe.nebulaxr`.
3. Run the workflow again (**Actions → Run workflow**).

## Build locally

Xcode 27 is required (iOS 27 SDK). Open `NebulaXR.xcodeproj`, choose your team and run on an iPhone.

```sh
python3 Verification/fetch_depth_model.py  # optional: the 2D-to-3D model
swift test --package-path Core      # logic tests
sh Verification/run_shader_tests.sh # shader maths on the CPU
```

## Documents

[Architecture](docs/ARCHITECTURE.md) · [Features](docs/FEATURE_MATRIX.md) · [Compatibility](docs/COMPATIBILITY.md) · [Device test checklist](docs/TESTING.md) · [Roadmap](docs/ROADMAP.md) · [Privacy](docs/PRIVACY.md) · [Licensing](docs/LICENSING.md) · [App Store checklist](docs/APP_STORE_CHECKLIST.md)
