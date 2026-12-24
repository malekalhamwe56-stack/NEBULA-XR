import AVFoundation
import NebulaCore
import UIKit

@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var index: LibraryIndex
    private let folder: URL

    private init() {
        let videos = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Videos", isDirectory: true)
        try? FileManager.default.createDirectory(at: videos, withIntermediateDirectories: true)
        folder = videos
        index = Storage.load(LibraryIndex.self, "library.json") ?? LibraryIndex()
    }

    func url(for video: LibraryVideo) -> URL { folder.appendingPathComponent(video.fileName) }

    func importFile(at source: URL, title: String? = nil) async throws -> LibraryVideo {
        let ext = source.pathExtension.isEmpty ? "mp4" : source.pathExtension
        let name = UUID().uuidString + "." + ext
        let destination = folder.appendingPathComponent(name)
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.copyItem(at: source, to: destination)
        }.value
        let video = index.add(fileName: name, title: title ?? source.deletingPathExtension().lastPathComponent)
        save()
        return video
    }

    /// Moves a file this app made into the library.
    func adopt(_ file: URL, title: String) async throws -> LibraryVideo {
        let name = UUID().uuidString + "." + (file.pathExtension.isEmpty ? "mov" : file.pathExtension)
        try FileManager.default.moveItem(at: file, to: folder.appendingPathComponent(name))
        let video = index.add(fileName: name, title: title)
        save()
        return video
    }

    func delete(_ video: LibraryVideo) {
        if PlayerEngine.shared.video?.id == video.id { PlayerEngine.shared.close() }
        try? FileManager.default.removeItem(at: url(for: video))
        index.remove(video.id)
        save()
    }

    func update(_ video: LibraryVideo) {
        index.update(video)
        save()
    }

    func savePosition(_ id: UUID, position: Double, duration: Double) {
        index.savePosition(id, position: position, duration: duration)
        save()
    }

    var storageBytes: Int64 {
        index.videos.reduce(Int64(0)) { total, video in
            let size = (try? url(for: video).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            return total + Int64(size)
        }
    }

    private func save() { Storage.save(index, "library.json") }
}

@MainActor
final class PlayerEngine: ObservableObject {
    static let shared = PlayerEngine()

    let player = AVPlayer()
    @Published private(set) var video: LibraryVideo?
    @Published private(set) var isPlaying = false
    @Published private(set) var time = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var isHDR = false
    @Published private(set) var isProtected = false
    @Published private(set) var failed = false
    /// Clockwise quarter turns needed to show the decoded frame upright.
    private(set) var rotation = 0

    /// Set while something from the IPTV account plays.
    @Published private(set) var stream: Stream?
    @Published private(set) var isBuffering = false

    struct Stream: Equatable {
        var item: MediaItem
        var episode: MediaEpisode?
        var isLive: Bool { item.kind == .live }
    }

    private var itemObservation: NSKeyValueObservation?
    private var output: AVPlayerItemVideoOutput?
    private var lastFrame: CVPixelBuffer?
    private var statusObservation: NSKeyValueObservation?
    private var sizeObservation: NSKeyValueObservation?
    private var timeToken: Any?
    private var loadID = UUID()
    private var lastSave = Date.distantPast

    private init() {
        player.usesExternalPlaybackWhileExternalScreenIsActive = false
        let centre = NotificationCenter.default
        centre.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PlayerEngine.shared.handOver(true) }
        }
        centre.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PlayerEngine.shared.handOver(false) }
        }
        statusObservation = player.observe(\.timeControlStatus) { [weak self] player, _ in
            let playing = player.timeControlStatus != .paused
            let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            Task { @MainActor in
                self?.isBuffering = waiting
                self?.isPlaying = playing
                UIApplication.shared.isIdleTimerDisabled = playing
            }
        }
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] now in
            Task { @MainActor in self?.tick(now.seconds) }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                               object: nil, queue: .main) { _ in
            Task { @MainActor in IPTVStore.shared.playNext() }
        }
    }

    /// Plays from the person's IPTV account, trying each address until one works.
    func open(_ requested: Stream, title: String, addresses: [URL], from position: Double) {
        savePosition()
        player.pause()
        let id = UUID()
        loadID = id
        output = nil
        lastFrame = nil
        rotation = 0
        isProtected = false
        isHDR = false
        failed = false
        duration = 0
        time = position
        lastSave = Date()
        stream = requested
        let shown = LibraryVideo.streamed(title: title)
        video = shown
        AppModel.shared.videoOpened(shown)
        SubtitleEngine.shared.videoChanged(shown.id)
        SceneAnalyzer.shared.resetStabiliser()
        DepthEstimator.shared.reset()
        attempt(addresses[...], from: position, load: id)
    }

    private func attempt(_ addresses: ArraySlice<URL>, from position: Double, load id: UUID) {
        guard loadID == id else { return }
        guard let address = addresses.first else {
            failed = true
            isBuffering = false
            player.replaceCurrentItem(with: nil)
            return
        }
        let item = AVPlayerItem(url: address)
        item.preferredForwardBufferDuration = stream?.isLive == true ? 6 : 0
        output = nil
        sizeObservation = item.observe(\.presentationSize) { _, _ in
            Task { @MainActor in DisplayCoordinator.shared.relayout() }
        }
        itemObservation = item.observe(\.status) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor in
                guard let self, self.loadID == id, self.player.currentItem === item else { return }
                if status == .failed {
                    self.attempt(addresses.dropFirst(), from: position, load: id)
                } else if status == .readyToPlay {
                    self.started(item, from: position)
                }
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
    }

    private func started(_ item: AVPlayerItem, from position: Double) {
        let length = item.duration.seconds
        duration = length.isFinite && stream?.isLive != true ? length : 0
        AppModel.shared.updateViewMode()   // attaches the enhancer's frame output
        applySound()
        if position > 5, duration > 0 { seek(to: position) }
        player.play()
        DisplayCoordinator.shared.refresh()
    }

    func open(_ requested: LibraryVideo) async {
        savePosition()
        player.pause()
        let id = UUID()
        loadID = id
        let target = LibraryStore.shared.index.video(requested.id) ?? requested
        let asset = AVURLAsset(url: LibraryStore.shared.url(for: target))
        let protected = (try? await asset.load(.hasProtectedContent)) ?? false
        let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        let hdrTracks = (try? await asset.loadTracks(withMediaCharacteristic: .containsHDRVideo)) ?? []
        let length = (try? await asset.load(.duration))?.seconds ?? 0
        var transform = CGAffineTransform.identity
        if let track = tracks.first, let value = try? await track.load(.preferredTransform) {
            transform = value
        }
        guard loadID == id else { return }
        stream = nil
        itemObservation = nil
        guard !tracks.isEmpty else {
            failed = true
            return
        }

        failed = false
        let item = AVPlayerItem(asset: asset)
        output = nil
        lastFrame = nil
        rotation = VideoOrientation.quarterTurns(a: Double(transform.a), b: Double(transform.b))
        isProtected = protected
        isHDR = !hdrTracks.isEmpty
        duration = length.isFinite ? length : 0
        time = target.position
        lastSave = Date()
        video = target
        sizeObservation = item.observe(\.presentationSize) { _, _ in
            Task { @MainActor in DisplayCoordinator.shared.relayout() }
        }
        player.replaceCurrentItem(with: item)
        AppModel.shared.videoOpened(target)
        SubtitleEngine.shared.videoChanged(target.id)
        SceneAnalyzer.shared.resetStabiliser()
        DepthEstimator.shared.reset()
        AppModel.shared.updateViewMode()
        applySound()
        if target.position > 5 {
            _ = await player.seek(to: CMTime(seconds: target.position, preferredTimescale: 600))
        }
        guard loadID == id else { return }
        player.play()
        DisplayCoordinator.shared.refresh()
    }

    func close() {
        savePosition()
        loadID = UUID()
        player.replaceCurrentItem(with: nil)
        output = nil
        lastFrame = nil
        video = nil
        stream = nil
        itemObservation = nil
        failed = false
        time = 0
        duration = 0
        SubtitleEngine.shared.videoChanged(nil)
        DisplayCoordinator.shared.refresh()
    }

    /// Sound effects and spatial audio for the open video.
    func applySound() {
        guard let item = player.currentItem else { return }
        let model = AppModel.shared
        SharedAudioSettings.shared.set(model.sound)
        item.allowedAudioSpatializationFormats = model.spatialAudio ? .monoStereoAndMultichannel : .multichannel
        if model.sound.isNeutral || isProtected {
            item.audioMix = nil
        } else if item.audioMix == nil {
            Task { [weak self] in
                let mix = await AudioTap.mix(for: item.asset)
                if self?.player.currentItem === item && !AppModel.shared.sound.isNeutral { item.audioMix = mix }
            }
        }
    }

    /// Attaches the pixel output only while enhancing. Without it the system player keeps HDR.
    func setEnhancement(_ wanted: Bool) {
        guard let item = player.currentItem else { return }
        let use = wanted && !isProtected
        if use, output == nil {
            let settings: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
                ]
            ]
            let added = AVPlayerItemVideoOutput(outputSettings: settings)
            item.add(added)
            output = added
            if !isPlaying { seek(to: time) }
        } else if !use, let old = output {
            item.remove(old)
            output = nil
            lastFrame = nil
        }
    }

    /// Latest decoded frame. Cached so the phone and the glasses can both draw it.
    func currentFrame() -> CVPixelBuffer? {
        guard let output else { return nil }
        let itemTime = output.itemTime(forHostTime: CACurrentMediaTime())
        if output.hasNewPixelBuffer(forItemTime: itemTime),
           let buffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) {
            lastFrame = buffer
        }
        return lastFrame
    }

    /// iPhone apps cannot draw in the background, but iOS can go on playing a film on a connected display
    /// by itself. Our own picture settings do not apply meanwhile.
    private func handOver(_ leaving: Bool) {
        let content = DisplayCoordinator.shared.content
        let wanted = leaving && AppModel.shared.keepFilm && isPlaying && (content == .enhanced || content == .system)
        guard wanted || !leaving else { return }
        player.audiovisualBackgroundPlaybackPolicy = wanted ? .continuesIfPossible : .automatic
        player.usesExternalPlaybackWhileExternalScreenIsActive = wanted
    }

    func togglePlay() {
        guard video != nil else { return }
        if isPlaying {
            player.pause()
            savePosition()
        } else {
            if duration > 0, time >= duration - 0.5 { seek(to: 0) }
            player.play()
        }
    }

    func seek(to seconds: Double) {
        guard stream == nil || duration > 0 else { return }   // live channels have no timeline
        let target = max(0, duration > 0 ? min(seconds, duration) : seconds)
        time = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Changes settings stored with the open video, without overwriting its saved position.
    func changeVideo(_ change: (inout LibraryVideo) -> Void) {
        if stream != nil, var shown = video {
            change(&shown)
            video = shown
            return
        }
        guard let id = video?.id, var current = LibraryStore.shared.index.video(id) else { return }
        change(&current)
        LibraryStore.shared.update(current)
        video = current
    }

    func savePosition() {
        guard let video else { return }
        lastSave = Date()
        if let stream {
            if time > 5 || stream.isLive {
                IPTVStore.shared.record(stream, position: stream.isLive ? 0 : time, duration: duration)
            }
            return
        }
        LibraryStore.shared.savePosition(video.id, position: time, duration: duration)
    }

    private func tick(_ seconds: Double) {
        guard video != nil, seconds.isFinite else { return }
        time = seconds
        SubtitleEngine.shared.update(time: seconds)
        DisplayCoordinator.shared.showSubtitle(SubtitleEngine.shared.line)
        if isPlaying, Date().timeIntervalSince(lastSave) > 5 { savePosition() }
    }
}
