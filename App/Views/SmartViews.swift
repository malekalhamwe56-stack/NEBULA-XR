import NebulaCore
import SwiftUI
import Translation
import UniformTypeIdentifiers

private struct PlayingSection: View {
    @ObservedObject private var player = PlayerEngine.shared

    var body: some View {
        if player.video != nil {
            Section {
                PlayerSurface()
                TransportControls()
            }
        }
    }
}

private let languages: [(code: String, name: String)] = [
    ("ar-SA", "العربية"), ("en-US", "English"), ("fr-FR", "Français"), ("de-DE", "Deutsch"),
    ("es-ES", "Español"), ("it-IT", "Italiano"), ("nl-NL", "Nederlands"), ("tr-TR", "Türkçe"),
    ("ja-JP", "日本語"), ("ko-KR", "한국어"), ("zh-CN", "中文")
]

private struct LanguagePicker: View {
    let title: LocalizedStringKey
    @Binding var code: String

    var body: some View {
        Picker(title, selection: $code) {
            ForEach(languages, id: \.code) { Text(verbatim: $0.name).tag($0.code) }
        }
    }
}

struct SubtitlesView: View {
    @ObservedObject private var engine = SubtitleEngine.shared
    @ObservedObject private var player = PlayerEngine.shared
    @State private var spoken = "en-US"
    @State private var into = "ar-SA"
    @State private var translation: TranslationSession.Configuration?
    @State private var importing = false
    @State private var exported: URL?

    var body: some View {
        List {
            PlayingSection()
            if player.video == nil {
                Text("Open a video in Cinema first")
            } else {
                if !engine.status.isEmpty {
                    Section {
                        HStack {
                            if engine.working { ProgressView() }
                            Text(L(engine.status))
                        }
                    }
                }
                Section("Show") {
                    Toggle("Subtitles", isOn: $engine.shown)
                    Toggle("Show the translation", isOn: $engine.preferTranslation)
                    Toggle("Read the translation aloud", isOn: $engine.voiceOver)
                }
                Section {
                    LanguagePicker(title: "Spoken language", code: $spoken)
                    Button("Create subtitles from the audio") {
                        Task { await engine.transcribe(language: spoken) }
                    }
                    .disabled(engine.working || player.isProtected)
                    Button("Import a subtitle file") { importing = true }
                } header: {
                    Text("Source")
                } footer: {
                    Text("Recognition runs on the iPhone. The language model may be downloaded once.")
                }
                Section("Translation") {
                    LanguagePicker(title: "Translate into", code: $into)
                    Button("Translate subtitles") { startTranslation() }
                        .disabled(engine.cues.isEmpty || engine.working)
                }
                if !engine.cues.isEmpty {
                    Section {
                        LabeledContent("Lines") { Text(verbatim: "\(engine.cues.count)") }
                        Button("Export as SRT") { exported = engine.exportFile(translated: engine.preferTranslation) }
                        if let exported {
                            ShareLink("Share the exported file", item: exported)
                        }
                        Button("Delete subtitles", role: .destructive) { engine.delete() }
                    }
                }
            }
        }
        .nebulaList()
        .navigationTitle("Subtitles")
        .translationTask(translation) { session in
            await SubtitleEngine.shared.translate(with: session)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            if case .success(let url) = result { engine.importFile(url) }
        }
    }

    private func startTranslation() {
        engine.translationLanguage = into
        let source = Locale.Language(identifier: spoken)
        let target = Locale.Language(identifier: into)
        if translation?.source == source && translation?.target == target {
            translation?.invalidate()
        } else {
            translation = TranslationSession.Configuration(source: source, target: target)
        }
    }
}

struct DirectorView: View {
    @ObservedObject private var analyzer = SceneAnalyzer.shared
    @ObservedObject private var model = AppModel.shared

    private func title(_ kind: SceneKind) -> String {
        switch kind {
        case .dark: return "Dark scene"
        case .bright: return "Bright scene"
        case .people: return "People"
        case .nature: return "Nature"
        case .animation: return "Animation"
        case .text: return "Text or screen"
        case .neutral: return "General"
        }
    }

    var body: some View {
        List {
            PlayingSection()
            Section {
                Button {
                    model.startMovieExperience()
                } label: {
                    Label("Start the movie experience", systemImage: "sparkles.tv")
                }
            } footer: {
                Text("Turns on enhancement, the auto director, ambient glow and subtitles in one step.")
            }
            Section {
                Toggle("Auto director", isOn: $analyzer.autoDirector)
                LabeledContent("Current scene") { Text(L(title(analyzer.scene))) }
            } footer: {
                Text("Measures each scene and nudges your settings gradually. It never changes protected video.")
            }
            if let id = analyzer.suggestion, let profile = model.profiles.profile(id: id) {
                Section("Suggested from your choices") {
                    Button { model.apply(profile) } label: { ProfileName(profile: profile) }
                }
            }
            Section {
                Toggle("Video stabiliser", isOn: $analyzer.stabilise)
            } footer: {
                Text("Experimental. Reduces camera shake by shifting and slightly enlarging the picture.")
            }
            Section {
                Button("Forget my preferences", role: .destructive) { analyzer.forgetPreferences() }
            }
        }
        .nebulaList()
        .navigationTitle("Auto director")
    }
}

struct AssistantView: View {
    @ObservedObject private var assistant = Assistant.shared
    @StateObject private var voice = VoiceCapture()
    @State private var input = ""
    @State private var language = Locale.current.language.languageCode?.identifier == "ar" ? "ar-SA" : "en-US"

    var body: some View {
        List {
            Section {
                ForEach(assistant.lines) { line in
                    HStack {
                        if line.fromUser { Spacer() }
                        Group {
                            if line.localised { Text(L(line.text)) } else { Text(verbatim: line.text) }
                        }
                        .padding(10)
                        .background(line.fromUser ? Theme.accent.opacity(0.4) : Theme.card,
                                    in: RoundedRectangle(cornerRadius: 12))
                        if !line.fromUser { Spacer() }
                    }
                }
                if assistant.thinking { ProgressView() }
            } footer: {
                Text("Try: play, pause, back 30 seconds, bigger screen, night mode, open YouTube. Arabic works too.")
            }
            Section {
                TextField("Ask or give a command", text: $input)
                    .onSubmit(send)
                if voice.listening {
                    Text(verbatim: voice.text)
                    Button("Stop and send") {
                        let spoken = voice.text
                        voice.stop()
                        Task { await assistant.submit(spoken) }
                    }
                } else {
                    Button {
                        Task { await voice.start(language: language) }
                    } label: {
                        Label("Speak", systemImage: "mic")
                    }
                }
                LanguagePicker(title: "Voice language", code: $language)
                if !voice.problem.isEmpty { Text(L(voice.problem)).foregroundStyle(.red) }
            } footer: {
                Text("Speech may be processed by Apple's servers for some languages.")
            }
        }
        .nebulaList()
        .navigationTitle("Assistant")
        .onDisappear { voice.stop() }
    }

    private func send() {
        let text = input
        input = ""
        Task { await assistant.submit(text) }
    }
}

struct TranslatorView: View {
    @StateObject private var voice = VoiceCapture()
    @State private var from = "en-US"
    @State private var into = "ar-SA"
    @State private var translated = ""
    @State private var configuration: TranslationSession.Configuration?
    @State private var failed = false

    var body: some View {
        List {
            Section {
                LanguagePicker(title: "From", code: $from)
                LanguagePicker(title: "Translate into", code: $into)
                if voice.listening {
                    Button("Stop and translate") {
                        voice.stop()
                        translate()
                    }
                } else {
                    Button {
                        translated = ""
                        Task { await voice.start(language: from) }
                    } label: {
                        Label("Listen", systemImage: "mic")
                    }
                }
                if !voice.problem.isEmpty { Text(L(voice.problem)).foregroundStyle(.red) }
            } footer: {
                Text("The microphone is on only between Listen and Stop. Speech may be processed by Apple's servers for some languages.")
            }
            if !voice.text.isEmpty {
                Section("Heard") { Text(verbatim: voice.text) }
            }
            if !translated.isEmpty {
                Section("Translation") { Text(verbatim: translated).font(.title3) }
            }
            if failed { Text("Translation failed") }
        }
        .nebulaList()
        .navigationTitle("Live translator")
        .translationTask(configuration) { session in
            let text = await MainActor.run { voice.text }
            guard !text.isEmpty else { return }
            do {
                let response = try await session.translate(text)
                await MainActor.run { translated = response.targetText }
            } catch {
                await MainActor.run { failed = true }
            }
        }
        .onDisappear { voice.stop() }
    }

    private func translate() {
        failed = false
        let source = Locale.Language(identifier: from)
        let target = Locale.Language(identifier: into)
        if configuration?.source == source && configuration?.target == target {
            configuration?.invalidate()
        } else {
            configuration = TranslationSession.Configuration(source: source, target: target)
        }
    }
}

struct MemoryView: View {
    @ObservedObject private var memory = VisualMemory.shared
    @ObservedObject private var library = LibraryStore.shared
    @ObservedObject private var model = AppModel.shared
    @State private var query = ""

    var body: some View {
        List {
            Section {
                TextField("Search for something you saw", text: $query)
                    .textInputAutocapitalization(.never)
                ForEach(Array(memory.search(query).enumerated()), id: \.offset) { _, entry in
                    if let video = library.index.video(entry.videoID) {
                        Button {
                            model.tab = .cinema
                            Task {
                                await PlayerEngine.shared.open(video)
                                PlayerEngine.shared.seek(to: entry.time)
                            }
                        } label: {
                            HStack {
                                Text(verbatim: video.title).lineLimit(1)
                                Spacer()
                                Text(verbatim: String(format: "%d:%02d", Int(entry.time) / 60, Int(entry.time) % 60))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            } footer: {
                Text("Matches text seen on screen in Arabic or English, and object names in English such as car, dog or beach.")
            }
            Section("Index your videos") {
                if let progress = memory.progress {
                    ProgressView(value: progress)
                }
                ForEach(library.index.videos) { video in
                    HStack {
                        Text(verbatim: video.title).lineLimit(1)
                        Spacer()
                        if memory.isIndexed(video.id) {
                            Button("Forget", role: .destructive) { memory.forget(video.id) }
                        } else {
                            Button("Index") { Task { await memory.index(video) } }
                                .disabled(memory.progress != nil)
                        }
                    }
                    .buttonStyle(.borderless)
                }
                Button("Forget everything", role: .destructive) { memory.forgetAll() }
            }
        }
        .nebulaList()
        .navigationTitle("Visual memory")
    }
}

struct RemasterView: View {
    @ObservedObject private var remaster = Remaster.shared
    @ObservedObject private var player = PlayerEngine.shared

    var body: some View {
        List {
            if let video = player.video {
                Section {
                    LabeledContent("Video") { Text(verbatim: video.title).lineLimit(1) }
                    Toggle("Reduce noise across frames", isOn: $remaster.options.denoise)
                        .disabled(!Remaster.denoiseSupported)
                    if remaster.options.denoise {
                        Slider(value: $remaster.options.strength, in: 0.1...1)
                    }
                    Toggle("Double the frame rate", isOn: $remaster.options.doubleRate)
                        .disabled(!Remaster.interpolationSupported)
                    Toggle("Double the resolution", isOn: $remaster.options.upscale)
                        .disabled(!Remaster.upscaleSupported)
                } footer: {
                    Text("Uses Apple's video processing on the iPhone and saves a new copy; the original is kept. Keep the app open while it works. A disabled option is not supported on this iPhone.")
                }
                Section {
                    if let progress = remaster.progress {
                        ProgressView(value: progress)
                        Button("Cancel", role: .destructive) { remaster.cancel() }
                    } else {
                        Button("Make an enhanced copy") { remaster.start(video) }
                            .disabled(player.isProtected)
                    }
                    if !remaster.status.isEmpty { Text(L(remaster.status)) }
                }
            } else {
                Text("Open a video in Cinema first")
            }
        }
        .nebulaList()
        .navigationTitle("Enhanced copy")
    }
}
