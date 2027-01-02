import NebulaCore
import SwiftUI
import UIKit

struct MoreView: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        NavigationStack {
            List {
                Section("Videos and pages") {
                    NavigationLink { LibraryView() } label: { Label("My videos", systemImage: "folder") }
                    NavigationLink { WorkspacesView() } label: { Label("Workspaces", systemImage: "rectangle.3.group") }
                }
                Section("Smart features") {
                    NavigationLink { DirectorView() } label: { Label("Auto director", systemImage: "wand.and.stars") }
                    NavigationLink { SubtitlesView() } label: { Label("Subtitles", systemImage: "captions.bubble") }
                    NavigationLink { AssistantView() } label: { Label("Assistant", systemImage: "bubble.left.and.bubble.right") }
                    NavigationLink { TranslatorView() } label: { Label("Live translator", systemImage: "globe") }
                    NavigationLink { RemasterView() } label: { Label("Enhanced copy", systemImage: "sparkles.rectangle.stack") }
                    NavigationLink { MemoryView() } label: { Label("Visual memory", systemImage: "magnifyingglass") }
                }
                Section("XR and sound") {
                    NavigationLink { TheatreView() } label: { Label("Theatre and 360°", systemImage: "theatermasks") }
                    NavigationLink { SoundView() } label: { Label("Sound", systemImage: "speaker.wave.3") }
                    NavigationLink { GesturesView() } label: { Label("Gestures and controller", systemImage: "hand.raised") }
                    NavigationLink { TogetherView() } label: { Label("Watch together", systemImage: "person.2.wave.2") }
                    Toggle("Status line on the glasses", isOn: $model.hud)
                    Toggle("Remind me to rest my eyes", isOn: $model.breakReminders)
                }
                NavigationLink { StatusView() } label: { Label("Glasses and iPhone", systemImage: "gauge.with.dots.needle.33percent") }
                NavigationLink { LensFitView() } label: { Label("Lens edges", systemImage: "eyeglasses") }
                NavigationLink { StudioView() } label: { Label("XR Studio", systemImage: "eyeglasses") }
                NavigationLink { FeatureStatusView() } label: { Label("Feature status", systemImage: "checklist") }
                NavigationLink { SettingsView() } label: { Label("Settings", systemImage: "gearshape") }
            }
            .nebulaList()
            .navigationTitle("Tools")
        }
    }
}

struct StudioView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared

    private func offsetSlider(_ title: LocalizedStringKey, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: -0.4...0.4).environment(\.layoutDirection, .leftToRight)
        }
    }

    private func channelSlider(_ title: LocalizedStringKey, _ value: Binding<Float>) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: String(format: "%.1f px", value.wrappedValue)).monospacedDigit()
            }
            Slider(value: value, in: ChannelCorrection.range, step: 0.1)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    var body: some View {
        List {
            Section {
                LabeledContent("Screen size") { Slider(value: $model.screen.size, in: 0.3...1) }
                offsetSlider("Horizontal position", $model.screen.offsetX)
                offsetSlider("Vertical position", $model.screen.offsetY)
                Picker("Aspect ratio", selection: $model.screen.aspect) {
                    Text("Source").tag(AspectChoice.source)
                    Text(verbatim: "4:3").tag(AspectChoice.standard)
                    Text(verbatim: "16:9").tag(AspectChoice.wide)
                    Text(verbatim: "21:9").tag(AspectChoice.cinema)
                    Text(verbatim: "32:9").tag(AspectChoice.ultrawide)
                    Text("Custom").tag(AspectChoice.custom)
                }
                if model.screen.aspect == .custom {
                    LabeledContent("Custom ratio") {
                        Slider(value: $model.screen.customRatio, in: 1...4)
                    }
                    Text(verbatim: String(format: "%.2f : 1", model.screen.customRatio)).font(.footnote)
                }
                Toggle("Crop to fill", isOn: $model.screen.fill)
                LabeledContent("Screen curve") {
                    Slider(value: $model.screen.curvature, in: 0...1)
                }
                LabeledContent("Ambient glow") {
                    Slider(value: $model.screen.ambient, in: 0...1)
                }
                Button("Reset screen") { model.screen = ScreenSettings() }
                Toggle("Glasses are in 3D mode", isOn: $model.glassesStereoOutput)
            } header: {
                Text("Virtual screen")
            } footer: {
                Text("Anchoring, follow mode and distance are set on the glasses themselves; iOS apps cannot read their tracking.")
            }

            Section("Test pattern") {
                Picker("Pattern", selection: $model.testPattern) {
                    Text("None").tag(0)
                    Text("Colour bars").tag(1)
                    Text("Grey steps").tag(2)
                    Text("Grid").tag(3)
                    Text("Writing, white on black").tag(5)
                    Text("Writing, black on white").tag(6)
                }
                .disabled(display.info == nil)
            }

            Section {
                NavigationLink("Fringe sliders from BeastPlay") { FringeSlidersView() }
                Group {
                    channelSlider("Red horizontal", $model.correction.redX)
                    channelSlider("Red vertical", $model.correction.redY)
                    channelSlider("Blue horizontal", $model.correction.blueX)
                    channelSlider("Blue vertical", $model.correction.blueY)
                }
                .disabled(model.correction.slidersOn)   // the sliders of BeastPlay have their own
                NavigationLink("Colour by square") { FringeStudioView() }
                Button("Reset correction") { model.correction = ChannelCorrection() }
            } header: {
                Text("Colour fringe correction")
            } footer: {
                Text("Software compensation only. It does not change the lenses or the glasses' hardware.")
            }
        }
        .nebulaList()
        .navigationTitle("XR Studio")
        .onDisappear { model.testPattern = 0 }
    }
}

struct FeatureStatusView: View {
    private let features: [Feature] = {
        guard let url = Bundle.main.url(forResource: "features", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? FeatureCatalog.decode(data) else { return [] }
        return decoded
    }()

    private var language: String { Bundle.main.preferredLocalizations.first ?? "en" }

    private func title(_ status: FeatureStatus) -> String {
        switch status {
        case .built: return "Built, not yet tested on a device"
        case .partial: return "Partly built"
        case .onGlasses: return "Provided by the glasses"
        case .needsServer: return "Needs a paid server"
        case .notPossible: return "Not allowed by iOS"
        case .planned: return "Not built yet"
        }
    }

    var body: some View {
        List {
            ForEach(FeatureStatus.allCases, id: \.self) { status in
                let group = features.filter { $0.status == status }
                if !group.isEmpty {
                    Section(L(title(status))) {
                        ForEach(group) { feature in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: "\(feature.id). " + feature.name.text(language: language))
                                Text(verbatim: feature.note.text(language: language))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .nebulaList()
        .navigationTitle("Feature status")
    }
}

struct SettingsView: View {
    @State private var confirmingVideos = false
    @State private var confirmingBrowsing = false
    @ObservedObject private var library = LibraryStore.shared

    var body: some View {
        List {
            Section("Language") {
                Button("Change language in iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
            Section("Storage") {
                LabeledContent("Videos") {
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: library.storageBytes, countStyle: .file))
                }
                Button("Delete all videos", role: .destructive) { confirmingVideos = true }
                    .confirmationDialog("Delete all videos?", isPresented: $confirmingVideos) {
                        Button("Delete all videos", role: .destructive) {
                            for video in library.index.videos { library.delete(video) }
                        }
                    }
            }
            Section {
                Button("Clear browsing data", role: .destructive) { confirmingBrowsing = true }
                    .confirmationDialog("Clear history, tabs and website sign-ins?", isPresented: $confirmingBrowsing) {
                        Button("Clear browsing data", role: .destructive) {
                            BrowserModel.shared.clearBrowsingData()
                        }
                    }
                Button("Sign out of IPTV", role: .destructive) { IPTVStore.shared.signOut() }
            } header: {
                Text("Privacy")
            } footer: {
                Text("NEBULA XR has no server, account or analytics. Your videos stay on this iPhone. Your IPTV sign-in is kept in the Keychain and sent only to your provider. Websites you open have their own privacy rules.")
            }
        }
        .nebulaList()
        .navigationTitle("Settings")
    }
}
