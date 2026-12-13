# Architecture

```
NebulaXR (app)                                NebulaCore (Swift package, no UI)
├── Views/           SwiftUI screens          ├── Adjustments, Profiles
├── AppModel         settings and profiles    ├── Geometry   (screen, 3D, panes)
├── Player           library and AVPlayer     ├── Browser    (tabs, history, workspaces)
├── Renderer         Metal pipeline           ├── Performance (quality governor)
├── Display          external screen          ├── Library, Features
├── BrowserModel     WKWebView sessions
└── Shaders/         Video.metal, ColorMath.h
```

**Picture paths.** *System path*: `AVPlayerLayer`, unchanged, keeps HDR; used when enhancement is off and for protected content. *Enhanced path*: `AVPlayerItemVideoOutput` → Metal fragment shader → `MTKView`, SDR Rec.709.

**External display.** The glasses are a standard external screen. iOS 18–26 connect the scene declared in Info.plist; with the iOS 27 SDK the app also registers `UISceneAccessory.externalNonInteractive`. With nothing to show, the app leaves the screen to iOS mirroring.

**Web.** At most four live `WKWebView`s. The same view moves between the iPhone and the glasses, so playback and sign-in carry over. Video inside web pages is never read by the Metal pipeline.

**Load shedding.** GPU time, thermal state and Low Power Mode pick a processing level (full, reduced, minimal).

**Not present yet.** No backend, no AI models, no uploads. The planned cloud engine is a separate service that only receives files the user explicitly chooses.
