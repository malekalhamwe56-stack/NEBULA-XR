# Architecture

```
NebulaXR (app)                                NebulaCore (Swift package, no UI)
├── Views/           SwiftUI screens          ├── Adjustments, Profiles
├── AppModel         settings and profiles    ├── Geometry   (screen, 3D, panes)
├── Player           library and AVPlayer     ├── Browser    (tabs, history, workspaces)
├── Renderer         Metal pipeline           ├── Performance (quality governor)
├── Display          external screen          ├── Library, Features, ColorGrade (curves, LUT)
├── BrowserModel     WKWebView sessions       ├── Space (theatre, look tracking)
├── Grade            3D colour table, faces   ├── Subtitles, Commands, Director
├── Intelligence/    subtitles, assistant,    ├── AudioEffects (biquads, compressor)
│                    scene analysis, depth,   ├── Gestures, Together
│                    visual memory, remaster
├── XR/              motion, audio tap,
│                    gestures, together, HUD
└── Shaders/         Video.metal, ColorMath.h, SpaceMath.h
```

**Picture paths.** *System path*: `AVPlayerLayer`, unchanged, keeps HDR; used when enhancement is off and for protected content. *Enhanced path*: `AVPlayerItemVideoOutput` → Metal fragment shader → `MTKView`, SDR Rec.709.

**External display.** The glasses are a standard external screen. iOS 18–26 connect the scene declared in Info.plist; with the iOS 27 SDK the app also registers `UISceneAccessory.externalNonInteractive`. With nothing to show, the app leaves the screen to iOS mirroring.

**Web.** At most four live `WKWebView`s. The same view moves between the iPhone and the glasses, so playback and sign-in carry over. Video inside web pages is never read by the Metal pipeline.

**Load shedding.** GPU time, thermal state and Low Power Mode pick a processing level (full, reduced, minimal).

**Theatre and 360°.** A second fragment shader casts a ray per pixel from the look direction (iPhone gyroscope or drag) to a flat or curved screen, a sphere, or a room drawn by formula.

**On-device intelligence.** Vision (scene labels, faces, hand pose, text, stabilisation), Speech (subtitles, commands), Translation, Foundation Models (open questions, English only), VideoToolbox frame processors (exported copies) and one bundled Core ML depth model. Every request runs on the iPhone; nothing is uploaded. None of it touches protected video.

**Not present.** No backend and no uploads. The cloud engine (features 25, 47) would be a separate service that only receives files the user explicitly chooses.
