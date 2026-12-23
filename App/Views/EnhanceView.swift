import NebulaCore
import SwiftUI
import UniformTypeIdentifiers

extension AdjustmentKey {
    var title: String {
        switch self {
        case .exposure: return "Exposure"
        case .brightness: return "Brightness"
        case .contrast: return "Contrast"
        case .saturation: return "Saturation"
        case .vibrance: return "Vibrance"
        case .temperature: return "Temperature"
        case .tint: return "Tint"
        case .highlights: return "Highlights"
        case .shadows: return "Shadows"
        case .whites: return "Whites"
        case .blacks: return "Blacks"
        case .gamma: return "Gamma"
        case .hue: return "Hue"
        case .sharpness: return "Sharpness"
        case .denoise: return "Noise reduction"
        case .clarity: return "Local contrast"
        case .deblock: return "Compression repair"
        case .faceDetail: return "Face detail"
        case .grain: return "Film grain"
        case .vignette: return "Vignette"
        case .halation: return "Halation"
        }
    }
}

/// Shows the original picture for as long as the button is held.
private struct HoldToCompareStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(configuration.isPressed ? Theme.accent : Theme.accent)
            .onChange(of: configuration.isPressed) { _, pressed in
                AppModel.shared.holdingOriginal = pressed
            }
    }
}

private struct AdjustmentRow: View {
    @ObservedObject private var model = AppModel.shared
    let key: AdjustmentKey

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(L(key.title))
                Spacer()
                Text(verbatim: String(format: "%.2f", model.adjustments[key])).monospacedDigit()
                Button {
                    model.adjustments.reset(key)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .disabled(model.adjustments[key] == key.neutral)
            }
            Slider(value: Binding(get: { model.adjustments[key] }, set: { model.adjustments[key] = $0 }),
                   in: key.range)
        }
    }
}

struct EnhanceView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var player = PlayerEngine.shared
    @State private var naming = false
    @State private var name = ""
    @State private var importing = false
    @State private var importFailed = false
    @State private var exported: URL?

    var body: some View {
        NavigationStack {
            List {
                if player.video != nil {
                    Section {
                        PlayerSurface()
                        TransportControls()
                    }
                }
                Section {
                    Toggle("Enhancement", isOn: $model.enhancementOn)
                    SuperResolutionControls()
                    if player.video != nil, !model.upscaled.isEmpty {
                        LabeledContent("Resolution now") {
                            Text(verbatim: model.upscaled).monospacedDigit().environment(\.layoutDirection, .leftToRight)
                        }
                    }
                } footer: {
                    Text("Every frame is enlarged and sharpened on the GPU, in the browser and in the cinema. It makes the picture clearer but cannot bring back detail that the source never had.")
                }
                compareSection
                profileSection
                Section {
                    NavigationLink("Colour grading") { GradeView() }
                }
                Section("Adjustments") {
                    ForEach(AdjustmentKey.allCases) { AdjustmentRow(key: $0) }
                    Button("Reset all") { model.adjustments = ColorAdjustments() }
                }
                if let video = player.video {
                    Section("This video") {
                        Button("Remember these settings for this video") {
                            let values = model.adjustments
                            player.changeVideo { $0.adjustments = values }
                        }
                        if video.adjustments != nil {
                            Button("Forget settings for this video", role: .destructive) {
                                player.changeVideo { $0.adjustments = nil }
                            }
                        }
                    }
                }
            }
            .nebulaList()
            .navigationTitle("Picture")
            .alert("Name the profile", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Save") { model.saveProfile(named: name) }
                Button("Cancel", role: .cancel) {}
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                guard case .success(let url) = result else { return }
                do {
                    try model.importProfile(from: url)
                } catch {
                    importFailed = true
                }
            }
            .alert("That file is not a NEBULA profile", isPresented: $importFailed) {
                Button("OK") {}
            }
        }
    }

    private var compareSection: some View {
        Section("Compare") {
            Picker("Comparison", selection: $model.compare) {
                ForEach(CompareMode.allCases) { Text(L($0.title)).tag($0) }
            }
            if model.compare == .vertical || model.compare == .horizontal {
                Slider(value: $model.divider, in: 0.05...0.95)
                    .environment(\.layoutDirection, .leftToRight)
            }
            Button("Hold to see the original") {}
                .buttonStyle(HoldToCompareStyle())
        }
    }

    private var profileSection: some View {
        Section("Profiles") {
            ForEach(model.profiles.all) { profile in
                Button {
                    model.apply(profile)
                    exported = nil
                } label: {
                    HStack {
                        ProfileName(profile: profile)
                        Spacer()
                        if model.activeProfileID == profile.id { Image(systemName: "checkmark") }
                    }
                }
            }
            Button("Save current settings as a profile") {
                name = ""
                naming = true
            }
            Button("Import a profile") { importing = true }
            if let id = model.activeProfileID, let active = model.profiles.profile(id: id) {
                Button("Duplicate selected profile") { model.duplicateActiveProfile() }
                Button("Export selected profile") { exported = model.exportActiveProfile() }
                if let exported {
                    ShareLink("Share the exported file", item: exported)
                }
                if !active.isBuiltIn {
                    Button("Update selected profile") { model.updateActiveProfile() }
                    Button("Delete selected profile", role: .destructive) { model.deleteActiveProfile() }
                }
            }
        }
    }
}
