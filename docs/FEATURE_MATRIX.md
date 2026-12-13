# Feature matrix

Generated from `App/Resources/features.json`. **Built** and **Partial** mean the code exists; none of it is yet verified on a physical device. There are no integration or performance tests yet.

Built: 3, Partial: 17, On the glasses: 1, Not built: 28.

| # | Feature | Status | Class | Unit tests | Needs | What exists / limitation | Acceptance |
|--|--|--|--|--|--|--|--|
| 1 | AI Color Correction Pro | Partial | AI advanced | AdjustmentTests, shader tests | Metal | 13 colour and tone sliders plus sharpness and noise filter, presets and per-video memory. Classic GPU maths, no AI. RGB curves, per-hue HSL and colour wheels are missing. | Sliders change the picture live and survive a restart. |
| 2 | Smart HDR Enhancement | Partial | AI advanced | — | AVFoundation, EDR display | HDR sources are detected and can be played untouched by the system player. The enhanced path is SDR. | HDR stays HDR on a display that supports it, or the app says it does not. |
| 3 | AI 4K Upscaling | Not built | Cloud ultra | — | Core ML model or GPU server | No upscaling model is included. The glasses have a 1920×1200 panel per eye, so 4K can never be native optical output. | Measured quality gain over bilinear scaling on test clips. |
| 4 | Ultra Sharp AI | Partial | AI advanced | shader tests | Metal | Adaptive sharpening that limits halos. It is a filter, not an AI model. | No visible halo at full strength on the grid pattern. |
| 5 | AI Noise Reduction | Partial | AI advanced | shader tests | Metal | Edge-preserving filter within one frame. No AI model and no temporal filtering. | Noise drops on flat areas while edges stay sharp. |
| 6 | AI Video Restoration | Not built | Cloud ultra | — | GPU server | Needs a restoration model on a GPU server. | Restored clip rated better than the original in blind comparison. |
| 7 | Motion AI 120Hz | Not built | AI advanced | — | Optical flow model, 120 Hz display mode | No frame interpolation. The app only reports the refresh rate it measures. | Measured 120 new frames per second on the glasses. |
| 8 | OLED Black Optimizer | Partial | Real-time | shader tests | Metal | Black level, shadows, gamma and an OLED Black preset. | Near-black steps on the grey pattern stay distinguishable. |
| 9 | Cinema Infinity | Partial | Real-time | GeometryTests | External display scene | Screen size, position, aspect and crop. Distance is set on the glasses; no screen curvature. | Changes appear on the glasses immediately. |
| 10 | Infinite Multi-Screen | Partial | Experimental | GeometryTests, BrowserTests | External display scene, WKWebView | Up to four web pages side by side on the one external screen. They are not independent XR windows. | Each layout shows the chosen tabs without overlap. |
| 11 | AI 2D-to-3D Pro | Not built | AI advanced | — | Core ML depth model | Needs a depth estimation model. | Comfortable depth with no edge tearing on test clips. |
| 12 | VR Cinema 360 | Partial | Real-time | GeometryTests, shader tests | Metal, glasses 3D mode | Side-by-side and top-and-bottom 3D playback. No 180° or 360° projection. | Each eye receives its own half at the correct proportions. |
| 13 | Scene Intelligence | Not built | AI advanced | — | Core ML | Needs a scene classification model. | Scene labels match a labelled test set. |
| 14 | AI Auto Director | Not built | AI advanced | — | Feature 13 | Depends on Scene Intelligence. | Settings change without visible jumps. |
| 15 | Cinematic Profiles | Built | Real-time | ProfileTests | Metal | Twelve built-in looks plus your own, with import and export. | A profile applies at once and round-trips through export and import. |
| 16 | Gaming Vision | Partial | Real-time | — | Metal | Gaming preset and a measured frame rate. It cannot change other apps' games. | Preset applies and the frame rate shown is measured. |
| 17 | UltraWide Cinema | Partial | Real-time | GeometryTests | Metal | 4:3, 16:9, 21:9, 32:9 with letterbox or crop. No custom ratio. | The picture matches the chosen ratio. |
| 18 | Eye Comfort AI | Partial | Real-time | — | Metal | Warm and night presets. No break reminders. No medical claims. | Night preset visibly warms and dims the picture. |
| 19 | Smart Head Tracking | On the glasses | Real-time | — | Glasses firmware | Anchoring, follow and recentre run on the glasses. There is no official iOS SDK to read the sensors. | Set from the glasses' own menu. |
| 20 | AI Live Subtitles | Not built | AI advanced | — | Speech and Translation frameworks | No speech recognition yet. | Subtitles appear in sync with speech. |
| 21 | Spatial Audio Engine | Not built | Real-time | — | AVAudioEngine | The system's own audio output is used unchanged. | Verified with the actual output device. |
| 22 | Compression Fix AI | Not built | AI advanced | — | Core ML model | Needs an artefact removal model. | Blocking reduced on low-bitrate test clips. |
| 23 | XR Display Calibration | Partial | Real-time | — | External display scene | Test patterns, channel offsets, temperature and tint. Adjusted by eye, not measured. | Patterns appear on the glasses at full resolution. |
| 24 | Live A/B Comparison | Built | Real-time | shader tests | Metal | Split vertical or horizontal, side by side, and hold to see the original. | Both halves show the same frame. |
| 25 | Cloud AI Super Engine | Not built | Cloud ultra | — | Backend, GPU server, consent screen | No server exists. Nothing is uploaded. | A job runs only after explicit consent. |
| 26 | AI Personal Presets | Partial | AI advanced | ProfileTests, LibraryAndCatalogTests | Local storage | Your own profiles and per-video settings. No learning and no sync. | Saved settings return after a restart. |
| 27 | Smart Gesture Controller | Partial | Real-time | — | UIKit | Touch, a trackpad for web pages on the glasses, and keyboard shortcuts. No camera gestures. | The trackpad moves and clicks the pointer on the glasses. |
| 28 | AI Movie Experience | Not built | AI advanced | — | Features 13, 14 | Depends on features 13 and 14. | One switch prepares picture and sound. |
| 29 | Nebula Streaming Hub | Built | Real-time | BrowserTests | WKWebView, external display scene | Browser with tabs, bookmarks, history, workspaces and a remote for the glasses. Protected services may refuse to play in it. | YouTube plays on the glasses and the session is restored after a restart. |
| 30 | AI Cinema Director | Not built | AI advanced | — | Feature 13 | Depends on scene analysis. | Adjusts per scene without flicker. |
| 31 | Virtual IMAX Theater | Not built | Experimental | — | RealityKit or Metal scene | No 3D theatre environment yet. | Stable frame rate with the room rendered. |
| 32 | AI Ambient Cinema | Not built | Real-time | — | Metal | Not built. | Surround colour follows the picture without processing protected video. |
| 33 | AI Movie Companion | Not built | Cloud ultra | — | Backend | Needs a language model service. | Answers cite what it actually knows. |
| 34 | AI Voice Dubbing | Not built | Cloud ultra | — | Backend | Needs cloud speech models and rights to the content. | Speech stays in sync. |
| 35 | Optical Vision Correction | Partial | Real-time | shader tests | Metal | Manual red and blue offsets to reduce colour fringes. No automatic assistant. | Grid pattern fringes can be reduced by eye. |
| 36 | AI Local Contrast Pro | Not built | AI advanced | — | Metal | Not built. | No halos around high-contrast edges. |
| 37 | AI Face Detail Recovery | Not built | Cloud ultra | — | GPU server | Needs a face restoration model. | Identity is preserved. |
| 38 | Film Look Generator | Not built | Real-time | — | Metal | Grain and LUT import are not built. | A .cube file loads and applies. |
| 39 | AI Video Stabilizer | Not built | AI advanced | — | Vision | Not built. | Less shake on test clips. |
| 40 | Gaming Arena 360 | Not built | Experimental | — | Official iOS API not available | iOS apps cannot wrap other apps' games in a new scene. | Not planned for third-party games. |
| 41 | AI Gaming Optimizer | Partial | Real-time | PerformanceTests | ProcessInfo, Metal timings | Sheds processing when the iPhone is hot, in Low Power Mode or the GPU falls behind. | Processing level drops under thermal pressure. |
| 42 | Spatial Gaming HUD | Not built | Experimental | — | Official iOS API not available | iOS does not allow overlays on other apps. | Only inside NEBULA's own content. |
| 43 | Virtual Workspace 360 | Partial | Experimental | BrowserTests | WKWebView | Saved web page layouts on the external screen. Not a 360° desktop. | A saved workspace reopens with its pages and layout. |
| 44 | Nebula AI Assistant | Not built | Cloud ultra | — | Backend | Needs a language model service. | Commands change only what the user asked. |
| 45 | Universal Live Translator | Not built | AI advanced | — | Speech and Translation frameworks | Not built. | Translation shown only with consent to record. |
| 46 | AI Visual Memory | Not built | AI advanced | — | Vision, consent screen | Not built. Nothing is recorded. | Indexes only videos the user chose. |
| 47 | GPU Auto Scaling | Not built | Cloud ultra | — | GPU server | No server. Local load shedding is listed under feature 41. | Capacity follows queue length. |
| 48 | Social Cinema Universe | Not built | Cloud ultra | — | SharePlay | Needs a server or SharePlay. | Playback stays in sync between two devices. |
| 49 | AI Dream Environments | Not built | Experimental | — | Metal or RealityKit | Not built. | Stable frame rate. |
