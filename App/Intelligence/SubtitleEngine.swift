import AVFoundation
import Combine
import Foundation
import NebulaCore
import Speech
import Translation

/// Subtitles for the open video: imported files or on-device speech recognition,
/// optionally translated and read aloud.
@MainActor
final class SubtitleEngine: NSObject, ObservableObject {
    static let shared = SubtitleEngine()

    @Published private(set) var cues: [SubtitleCue] = []
    @Published var shown = true { didSet { update(time: PlayerEngine.shared.time) } }
    @Published var preferTranslation = true { didSet { update(time: PlayerEngine.shared.time) } }
    @Published var voiceOver = false {
        didSet { if !voiceOver { stopSpeaking() } }
    }
    @Published private(set) var line = ""
    @Published private(set) var working = false
    /// A localisation key describing the last result.
    @Published private(set) var status = ""
    @Published var translationLanguage = "ar"

    private var videoID: UUID?
    private var spokenStart = -1.0
    private let synthesizer = AVSpeechSynthesizer()

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    private func file(_ id: UUID) -> String { "subtitles-\(id.uuidString).json" }

    func videoChanged(_ id: UUID?) {
        stopSpeaking()
        videoID = id
        cues = id.flatMap { Storage.load([SubtitleCue].self, file($0)) } ?? []
        status = ""
        line = ""
        spokenStart = -1
    }

    private func store(_ new: [SubtitleCue], for id: UUID) {
        Storage.save(new, file(id))
        if id == videoID { cues = new }
    }

    func update(time: Double) {
        let cue = shown ? Subtitles.cue(at: time, in: cues) : nil
        let text = cue.map { preferTranslation ? ($0.translation ?? $0.text) : $0.text } ?? ""
        if text != line { line = text }
        guard voiceOver, let cue, cue.start != spokenStart, let translation = cue.translation,
              PlayerEngine.shared.isPlaying else { return }
        spokenStart = cue.start
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: translation)
        utterance.voice = AVSpeechSynthesisVoice(language: translationLanguage)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.1
        PlayerEngine.shared.player.volume = 0.2
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        PlayerEngine.shared.player.volume = 1
    }

    func importFile(_ url: URL) {
        guard let videoID else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = (try? Data(contentsOf: url)) ?? Data()
        // Many Arabic subtitle files still use the Windows Arabic encoding.
        let windowsArabic = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)))
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: windowsArabic) ?? ""
        let parsed = Subtitles.parse(text)
        guard !parsed.isEmpty else {
            status = "No subtitles were found in that file"
            return
        }
        store(parsed, for: videoID)
        status = "Subtitles imported"
    }

    func delete() {
        guard let videoID else { return }
        store([], for: videoID)
        status = ""
    }

    func exportFile(translated: Bool) -> URL? {
        guard !cues.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nebula-subtitles.srt")
        do {
            try Subtitles.srt(cues, translated: translated).write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    // MARK: Speech recognition

    /// Writes subtitles from the video's own audio. Runs on the iPhone.
    func transcribe(language: String) async {
        guard let video = PlayerEngine.shared.video, PlayerEngine.shared.stream == nil, !PlayerEngine.shared.isProtected, !working else { return }
        working = true
        status = "Listening to the audio"
        defer { working = false }
        do {
            guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language)) else {
                status = "On-device recognition does not support this language"
                return
            }
            let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                                reportingOptions: [], attributeOptions: [.audioTimeRange])
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                status = "Downloading the speech model"
                try await request.downloadAndInstall()
                status = "Listening to the audio"
            }

            let audio = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: audio) }
            let asset = AVURLAsset(url: LibraryStore.shared.url(for: video))
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                status = "The audio could not be read"
                return
            }
            try await session.export(to: audio, as: .m4a)

            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let collector = Task {
                var words: [TimedWord] = []
                for try await result in transcriber.results {
                    for run in result.text.runs {
                        guard let range = run.audioTimeRange else { continue }
                        words.append(TimedWord(text: String(result.text[run.range].characters),
                                               start: range.start.seconds, end: range.end.seconds))
                    }
                }
                return words
            }
            let input = try AVAudioFile(forReading: audio)
            if let last = try await analyzer.analyzeSequence(from: input) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
            let found = Subtitles.cues(from: try await collector.value)
            guard !found.isEmpty else {
                status = "No speech was recognised"
                return
            }
            store(found, for: video.id)
            status = "Subtitles created"
        } catch {
            status = "Speech recognition failed"
        }
    }

    // MARK: Translation

    /// Called from the view's translation task, which handles downloading the languages.
    func translate(with session: TranslationSession) async {
        guard let id = videoID, !cues.isEmpty, !working else { return }
        working = true
        status = "Translating"
        defer { working = false }
        var result = cues
        let requests = result.enumerated().map {
            TranslationSession.Request(sourceText: $0.element.text, clientIdentifier: String($0.offset))
        }
        do {
            for response in try await session.translations(from: requests) {
                if let key = response.clientIdentifier, let index = Int(key), result.indices.contains(index) {
                    result[index].translation = response.targetText
                }
            }
            store(result, for: id)
            status = "Translation finished"
        } catch {
            status = "Translation failed"
        }
    }
}

extension SubtitleEngine: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in PlayerEngine.shared.player.volume = 1 }
    }
}
