# Compatibility and platform limits

Checked December 2026.

| Topic | Fact | Effect on NEBULA XR |
|---|---|---|
| VITURE SDK | Offered for Linux, macOS, Windows, Android and Web, not iOS | No head-tracking data, brightness or lens control from the app |
| Panel | 1920×1200 per eye; 2D up to 120 Hz (with Mobile Dock Mini), 3D 3840×1200 up to 60 Hz | No 4K optical output; no 120 Hz 3D |
| 3DoF | Runs on the glasses | Anchoring and follow are set on the glasses |
| iOS 27 SDK | External display scenes must be registered as a scene accessory | Implemented; needs a device test |
| Background | iPhone apps cannot use the GPU in the background | Leaving the app returns the glasses to mirroring. A cinema film is handed to iOS external playback, which needs a device test; web videos can float in picture in picture |
| DRM | FairPlay content may refuse iPhone web or in-app playback; Netflix does not list iPhone browsers as supported | Use the service's own app; the glasses mirror it. HDCP behaviour needs a device test |
| Sign-in | Some providers may refuse embedded web views | Open the page outside NEBULA |

Sources: [VITURE developer](https://www.viture.com/developer), [VITURE Beast](https://www.viture.com/product/viture-beast-xr-glasses), [iOS 27 release notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes), [Netflix supported browsers](https://help.netflix.com/node/23742).
