# NEBULA XR

An independent iPhone companion app for XR glasses (developed for VITURE The Beast with iPhone 16 Pro Max). SwiftUI and Metal, English and Arabic.

**This is the first increment, not the finished product.** It has not yet been tested on a physical iPhone or on the glasses. See [the feature matrix](docs/FEATURE_MATRIX.md) for what exists and what does not.

## What is in this build

- Video import and playback, on the iPhone or on the glasses (external display)
- GPU picture adjustments, sharpening, noise filter, profiles, A/B comparison (classic filters, no AI model)
- Screen size, position, aspect ratio, side-by-side and top-and-bottom 3D, test patterns
- Streaming Hub: browser with tabs, favourites, history, workspaces, and a trackpad remote for the glasses

## TestFlight

Every push to `main` builds and tests on GitHub Actions. To upload to TestFlight:

1. In **Settings → Secrets and variables → Actions**, add `ASC_KEY_P8` (the whole App Store Connect API key file), `ASC_ISSUER_ID` and `APPLE_TEAM_ID`. Add `ASC_KEY_ID` if the key is not the one in the workflow.
2. In App Store Connect, create an app with bundle ID `com.malekalhamwe.nebulaxr`.
3. Run the workflow again (**Actions → Run workflow**).

## Build locally

Xcode 27 is required (iOS 27 SDK). Open `NebulaXR.xcodeproj`, choose your team and run on an iPhone.

```sh
swift test --package-path Core      # logic tests
sh Verification/run_shader_tests.sh # shader maths on the CPU
```

## Documents

[Architecture](docs/ARCHITECTURE.md) · [Features](docs/FEATURE_MATRIX.md) · [Compatibility](docs/COMPATIBILITY.md) · [Device test checklist](docs/TESTING.md) · [Roadmap](docs/ROADMAP.md) · [Privacy](docs/PRIVACY.md) · [Licensing](docs/LICENSING.md) · [App Store checklist](docs/APP_STORE_CHECKLIST.md)
