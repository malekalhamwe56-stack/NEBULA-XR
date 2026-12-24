import CoreTransferable
import NebulaCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Copies a video picked from Photos to a temporary file we can import.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "." + ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

struct PlayerSurface: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var player = PlayerEngine.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @ObservedObject private var subtitles = SubtitleEngine.shared

    var body: some View {
        ZStack {
            Color.black
            if player.failed {
                Text("This could not be played. iOS cannot open its format, or the provider is not sending it.")
                    .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.secondary).padding()
            } else if display.info != nil {
                HandoverPlayer()   // iOS can take the film to the glasses only from its own player
            } else if model.needsRenderer && !player.isProtected {
                MetalVideoView()
            } else {
                SystemVideoView()
            }
        }
        .overlay { if player.isBuffering && !player.failed { ProgressView().controlSize(.large) } }
        .overlay(alignment: .bottom) {
            if !subtitles.line.isEmpty {
                Text(verbatim: subtitles.line)
                    .font(.footnote.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(4)
                    .background(.black.opacity(0.6))
                    .foregroundStyle(.white)
                    .padding(.bottom, 4)
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .listRowInsets(EdgeInsets())
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct TransportControls: View {
    @ObservedObject private var player = PlayerEngine.shared

    private func clock(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, total % 60)
            : String(format: "%d:%02d", minutes, total % 60)
    }

    var body: some View {
        VStack {
            if player.stream?.isLive == true {
                Label("Live", systemImage: "dot.radiowaves.left.and.right").font(.footnote.bold()).foregroundStyle(Theme.accent)
            } else {
                Slider(value: Binding(get: { player.time }, set: { player.seek(to: $0) }),
                       in: 0...max(player.duration, 1))
            }
            HStack {
                Text(verbatim: clock(player.time))
                Spacer()
                Button { player.seek(to: player.time - 10) } label: { Image(systemName: "gobackward.10") }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Spacer()
                Button { player.togglePlay() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.largeTitle)
                }
                .keyboardShortcut(.space, modifiers: [])
                Spacer()
                Button { player.seek(to: player.time + 10) } label: { Image(systemName: "goforward.10") }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Spacer()
                Text(verbatim: clock(player.duration))
            }
            .monospacedDigit()
            .buttonStyle(.borderless)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// 3D, HDR and output choices for whatever is open.
struct PlaybackOptions: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var player = PlayerEngine.shared
    @ObservedObject private var display = DisplayCoordinator.shared

    var body: some View {
        Section("Playback") {
            Toggle("Show on glasses", isOn: $display.showVideo)
            if display.info != nil { AwayButton() }
            Toggle("Keep the film on the glasses when I leave the app", isOn: $model.keepFilm)
            Picker("3D format", selection: Binding(
                get: { player.video?.stereo ?? .mono },
                set: { value in player.changeVideo { $0.stereo = value } })) {
                Text("2D").tag(StereoFormat.mono)
                Text("Side by side").tag(StereoFormat.sideBySide)
                Text("Top and bottom").tag(StereoFormat.topBottom)
            }
            Toggle("Glasses are in 3D mode", isOn: $model.glassesStereoOutput)
            if (player.video?.stereo ?? .mono) == .mono {
                if DepthEstimator.shared.available {
                    VStack(alignment: .leading) {
                        Text("2D to 3D depth")
                        Slider(value: $model.convert3D, in: 0...1)
                        Text("Estimated on the iPhone a few times a second. Needs the glasses in 3D mode.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Text("2D to 3D is not included in this build.").foregroundStyle(.secondary)
                }
            }
            if player.isHDR {
                if model.enhancementOn {
                    Text("HDR source: the enhanced picture is SDR. Turn enhancement off to keep HDR.")
                        .font(.footnote)
                } else {
                    Text("HDR source: played by the system player without changes.").font(.footnote)
                }
            }
            if player.isProtected {
                Text("Protected video: played by the system player without processing.").font(.footnote)
            }
            Button("Close video") { player.close() }
        }
    }
}

/// Films the person keeps on the iPhone.
struct LibraryView: View {
    @ObservedObject private var player = PlayerEngine.shared
    @ObservedObject private var library = LibraryStore.shared
    @State private var importingFiles = false
    @State private var photo: PhotosPickerItem?
    @State private var busy = false
    @State private var importFailed = false

    var body: some View {
        Group {
            List {
                if player.video != nil {
                    Section {
                        PlayerSurface()
                        TransportControls()
                    }
                    PlaybackOptions()
                }
                librarySection
            }
            .nebulaList()
            .navigationTitle("My videos")
            .fileImporter(isPresented: $importingFiles, allowedContentTypes: [.movie]) { result in
                if case .success(let url) = result {
                    Task { await importFile(url, title: nil) }
                }
            }
            .onChange(of: photo) { _, item in
                if let item { Task { await importPhoto(item) } }
            }
            .alert("The video could not be imported", isPresented: $importFailed) {
                Button("OK") {}
            }
        }
    }

    private var librarySection: some View {
        Section("Library") {
            Button { importingFiles = true } label: {
                Label("Import from Files", systemImage: "folder")
            }
            PhotosPicker(selection: $photo, matching: .videos) {
                Label("Import from Photos", systemImage: "photo.on.rectangle")
            }
            if busy { ProgressView() }
            if player.failed {
                Text("This file has no video that iOS can play.").foregroundStyle(.red)
            }
            ForEach(library.index.videos) { video in
                Button {
                    Task { await player.open(video) }
                } label: {
                    HStack {
                        Text(verbatim: video.title)
                        Spacer()
                        if player.video?.id == video.id { Image(systemName: "speaker.wave.2.fill") }
                    }
                }
            }
            .onDelete { offsets in
                let doomed = offsets.map { library.index.videos[$0] }
                for video in doomed { library.delete(video) }
            }
        }
    }

    private func importFile(_ url: URL, title: String?) async {
        busy = true
        defer { busy = false }
        do {
            let video = try await library.importFile(at: url, title: title)
            await player.open(video)
        } catch {
            importFailed = true
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        busy = true
        defer {
            busy = false
            photo = nil
        }
        guard let movie = try? await item.loadTransferable(type: PickedMovie.self) else {
            importFailed = true
            return
        }
        await importFile(movie.url, title: Date().formatted(date: .abbreviated, time: .shortened))
        try? FileManager.default.removeItem(at: movie.url)
    }
}
