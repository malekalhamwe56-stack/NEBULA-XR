# Testing

## Automated (every push)

- Core logic unit tests (adjustments, profiles, geometry, browser state, governor, library, catalog)
- Shader maths on the CPU against a shim (not a GPU test)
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
