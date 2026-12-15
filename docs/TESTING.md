# Testing

## Automated (every push)

- Core logic unit tests (adjustments, colour grading and LUTs, profiles, geometry, theatre and look tracking, subtitles, commands, auto director, audio filters, gestures, watch together, browser state, governor, library, catalog)
- Shader maths on the CPU against a shim (not a GPU test)
- Translation coverage (every visible English string has Arabic) and feature matrix up to date
- Device-SDK compile
- Simulator launch in English and Arabic with screenshots

There are no UI, integration or performance tests yet.

## On the iPhone and glasses (not yet done)

- [ ] Glasses detected; resolution and refresh rate on Home
- [ ] Import from Files and from Photos; playback with sound
- [ ] Video appears on the glasses; black bars and aspect are correct
- [ ] Sliders, profiles and comparison change the glasses picture
- [ ] HDR clip: system path keeps HDR
- [ ] 3D side-by-side clip with the glasses in 3D mode: depth is correct, not reversed
- [ ] Test patterns are sharp
- [ ] YouTube on the glasses; trackpad, click, scroll, play/pause
- [ ] Netflix, Disney+, Prime Video: record what each does in-app and mirrored
- [ ] Unplug and reconnect while playing
- [ ] 30 minutes of enhanced playback: temperature, battery, processing level
- [ ] Measured fps on Home in 60 Hz and 120 Hz modes
- [ ] Arabic layout on every screen
- [ ] Colour curves, wheels and a .cube LUT change the glasses picture
- [ ] Theatre rooms, curve and ambient glow; turning the iPhone looks around; 360° clip
- [ ] 2D to 3D on a flat clip with the glasses in 3D mode: depth direction is correct, comfort after 10 minutes
- [ ] Enhanced copy of a 1080p clip: each option, time taken, temperature
- [ ] Subtitles from audio (English and Arabic), translation, voice-over ducking
- [ ] Assistant commands in Arabic and English; live translator
- [ ] Hand gestures in normal room light; a game controller
- [ ] Watch together between two iPhones
- [ ] Sound effects audible and not distorted
