import NebulaCore
import SwiftUI

private func presetTitle(_ id: String) -> String {
    switch id {
    case "theatre": return "Movie theatre"
    case "imax": return "Giant screen"
    case "stargazing": return "Under the stars"
    case "sunset": return "Sunset"
    case "orbit": return "Deep space"
    default: return "By the sea"
    }
}

struct TheatreView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var player = PlayerEngine.shared
    @State private var lastDrag = CGSize.zero

    var body: some View {
        List {
            if player.video != nil {
                Section {
                    PlayerSurface()
                        .gesture(DragGesture()
                            .onChanged { value in
                                MotionLook.shared.drag(dx: Double(value.translation.width - lastDrag.width) * 0.004,
                                                       dy: Double(value.translation.height - lastDrag.height) * 0.004)
                                lastDrag = value.translation
                            }
                            .onEnded { _ in lastDrag = .zero })
                    TransportControls()
                } footer: {
                    Text("Drag on the picture to look around.")
                }
            }
            Section("Room") {
                Toggle("Theatre mode", isOn: Binding(
                    get: { model.space.mode == .theatre },
                    set: { model.space.mode = $0 ? .theatre : .flat }))
                ForEach(SpaceSettings.presets, id: \.id) { preset in
                    Button {
                        var settings = preset.settings
                        settings.followPhone = model.space.followPhone
                        model.space = settings
                    } label: {
                        HStack {
                            Text(L(presetTitle(preset.id)))
                            Spacer()
                            if model.space.mode == .theatre && model.space.room == preset.settings.room
                                && model.space.screenDegrees == preset.settings.screenDegrees {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
            if model.space.mode == .theatre {
                Section("Screen") {
                    LabeledSlider(title: "Screen size", value: $model.space.screenDegrees, range: 20...90)
                    LabeledSlider(title: "Screen curve", value: $model.space.curve, range: 0...1)
                    LabeledSlider(title: "Screen height", value: $model.space.lift, range: -0.3...0.4)
                }
            }
            if player.video != nil {
                Section {
                    Picker("Video type", selection: Binding(
                        get: { player.video?.projection ?? .flat },
                        set: { value in model.setProjection(value) })) {
                        Text("Normal video").tag(ViewMode.flat)
                        Text("360°").tag(ViewMode.sphere360)
                        Text("180°").tag(ViewMode.sphere180)
                    }
                } footer: {
                    Text("For 360° and 180° videos that are in your library.")
                }
            }
            Section {
                Toggle("Look around by turning the iPhone", isOn: $model.space.followPhone)
                    .disabled(!MotionLook.shared.available)
                Button("Recentre") { MotionLook.shared.recenter() }
            } footer: {
                Text("The glasses' own head tracking is not available to iPhone apps, so the iPhone acts as the controller.")
            }
        }
        .nebulaList()
        .navigationTitle("Theatre and 360°")
    }
}

private struct LabeledSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading) {
            Text(title)
            Slider(value: $value, in: range)
        }
    }
}

struct SoundView: View {
    @ObservedObject private var model = AppModel.shared

    private func row(_ title: LocalizedStringKey, _ value: Binding<Float>, _ range: ClosedRange<Float>) -> some View {
        VStack(alignment: .leading) {
            Text(title)
            Slider(value: value, in: range)
        }
    }

    var body: some View {
        List {
            Section {
                row("Clearer dialogue", $model.sound.dialogue, 0...1)
                row("Night mode", $model.sound.night, 0...1)
                row("Sound stage width", $model.sound.width, 0...2)
                row("Bass", $model.sound.bass, -12...12)
                row("Treble", $model.sound.treble, -12...12)
                Button("Reset sound") { model.sound = AudioSettings() }
            } footer: {
                Text("For videos in your library. Websites and streaming services keep their own sound.")
            }
            Section {
                Toggle("Spatial audio on supported headphones", isOn: $model.spatialAudio)
            } footer: {
                Text("With AirPods, iOS adds head tracking; turn it on in Control Center.")
            }
        }
        .nebulaList()
        .navigationTitle("Sound")
    }
}

struct GesturesView: View {
    @ObservedObject private var gestures = GestureControl.shared
    @ObservedObject private var player = PlayerEngine.shared

    var body: some View {
        List {
            if player.video != nil {
                Section {
                    PlayerSurface()
                    TransportControls()
                }
            }
            Section {
                Toggle("Hand gestures with the front camera", isOn: Binding(
                    get: { gestures.cameraOn },
                    set: { on in Task { await gestures.setCamera(on) } }))
                if !gestures.problem.isEmpty { Text(L(gestures.problem)).foregroundStyle(.red) }
                if !gestures.lastAction.isEmpty {
                    LabeledContent("Last gesture") { Text(L(gestures.lastAction)) }
                }
            } header: {
                Text("Camera")
            } footer: {
                Text("Put the iPhone where it sees your hand. Hold an open palm to play or pause; sweep it sideways to skip. Nothing is recorded.")
            }
            Section {
                LabeledContent("Connected") {
                    if let name = gestures.controllerName {
                        Text(verbatim: name)
                    } else {
                        Text("None")
                    }
                }
            } header: {
                Text("Game controller")
            } footer: {
                Text("A plays or pauses, arrows skip, shoulders change the screen size, the right stick looks around, Y starts the movie experience.")
            }
        }
        .nebulaList()
        .navigationTitle("Gestures and controller")
        .onAppear { gestures.bindController() }
    }
}

struct TogetherView: View {
    @ObservedObject private var together = Together.shared

    var body: some View {
        List {
            Section {
                if together.hosting || together.searching {
                    Button("Stop", role: .destructive) { together.stop() }
                } else {
                    Button("Host: others follow my video") { together.host() }
                    Button("Join a friend nearby") { together.search() }
                }
            } footer: {
                Text("Everyone needs this app and their own copy of the video. Only play, pause and position are shared, encrypted, over the local network.")
            }
            if together.searching {
                Section("Nearby hosts") {
                    if together.hosts.isEmpty { ProgressView() }
                    ForEach(together.hosts, id: \.self) { host in
                        Button { together.join(host) } label: { Text(verbatim: host.displayName) }
                    }
                }
            }
            if !together.peers.isEmpty {
                Section("Connected") {
                    ForEach(together.peers, id: \.self) { Text(verbatim: $0) }
                }
            }
            if !together.note.isEmpty { Text(L(together.note)) }
        }
        .nebulaList()
        .navigationTitle("Watch together")
    }
}
