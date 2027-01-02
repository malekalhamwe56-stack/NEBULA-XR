import Foundation
import NebulaCore

enum Storage {
    static var folder: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url(name), options: .atomic)
    }
}

@MainActor
final class Debouncer {
    private var task: Task<Void, Never>?

    func schedule(_ work: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            work()
        }
    }
}

enum AppTab: Hashable {
    case home, cinema, enhance, more
}

enum CompareMode: Int, CaseIterable, Identifiable {
    case off, vertical, horizontal, sideBySide

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off: return "Off"
        case .vertical: return "Vertical"
        case .horizontal: return "Horizontal"
        case .sideBySide: return "Side by side"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    private struct Saved: Codable {
        var defaults: ColorAdjustments
        var screen: ScreenSettings
        var correction: ChannelCorrection
        var profiles: ProfileLibrary
        var enhancementOn: Bool
        var grade: ColorGrade?
        var lutName: String?
        var lutAmount: Float?
        var space: SpaceSettings?
        var sound: AudioSettings?
        var spatialAudio: Bool?
        var hud: Bool?
        var breakReminders: Bool?
        var convert3D: Float?
        var superResolution: Bool?
        var detail: Float?
        var lens: LensFit?
        var correctPages: Bool?
        /// The colour correction measured with the glasses has been put in once.
        var measured: Bool?
        /// The inner part and the edge have been set apart once.
        var zones: Bool?
        /// Every side has been turned the other way once.
        var turned: Bool?
        /// The triangles have become squares.
        var squares: Bool?
        var keepFilm: Bool?
    }

    @Published var tab = AppTab.home
    @Published var adjustments = ColorAdjustments() { didSet { adjustmentsChanged() } }
    @Published var enhancementOn = true {
        didSet {
            scheduleSave()
            PlayerEngine.shared.setEnhancement(needsRenderer)
            DisplayCoordinator.shared.refresh()
        }
    }
    @Published var space = SpaceSettings() { didSet { spaceChanged() } }
    @Published var sound = AudioSettings() {
        didSet {
            scheduleSave()
            PlayerEngine.shared.applySound()
        }
    }
    @Published var spatialAudio = true {
        didSet {
            scheduleSave()
            PlayerEngine.shared.applySound()
        }
    }
    @Published var hud = false { didSet { scheduleSave() } }
    /// Strength of 2D-to-3D conversion for flat videos; 0 is off.
    @Published var convert3D: Float = 0 { didSet { scheduleSave() } }
    /// Enlarges every frame to the display's own resolution on the GPU, then restores detail.
    @Published var superResolution = true { didSet { scheduleSave() } }
    @Published var detail: Float = 0.6 { didSet { scheduleSave() } }
    /// What the enlargement last did, source size and new size. Empty when it was not needed.
    @Published private(set) var upscaled = ""
    /// Ask iOS to go on showing a cinema film on the glasses while another app is open.
    @Published var keepFilm = true { didSet { scheduleSave() } }
    @Published var breakReminders = false {
        didSet {
            scheduleSave()
            HeadsUp.shared.restart()
        }
    }
    @Published var screen = ScreenSettings() {
        didSet {
            scheduleSave()
            DisplayCoordinator.shared.relayout()
        }
    }
    @Published var correction = ChannelCorrection.beast {
        didSet {
            keepCorrection()
            lensChanged()
        }
    }
    /// While true the glasses show what it looks like without the colour correction.
    @Published var fringePaused = false { didSet { if fringePaused != oldValue { DisplayCoordinator.shared.relayout() } } }
    var fringe: ChannelCorrection {
        guard !fringePaused else {
            var none = ChannelCorrection()
            none.tall = DisplayCoordinator.shared.tall
            return none
        }
        var value = correction
        value.tall = DisplayCoordinator.shared.tall
        // Only the squares that the shader names; the saved values stay as they are.
        if trialOn { value = FringePoints.put(trialPoints, into: value) }
        value = value.inUse
        value.offsetX = LensCentre.shared.offset.x
        value.offsetY = LensCentre.shared.offset.y
        return value
    }
    /// Nine points from a shader, tried out in the squares at their places.
    @Published var trialOn = UserDefaults.standard.bool(forKey: "fringeTrial") {
        didSet {
            UserDefaults.standard.set(trialOn, forKey: "fringeTrial")
            lensChanged()
        }
    }
    @Published private(set) var trialPoints = UserDefaults.standard.string(forKey: "fringeTrialText")
        .flatMap(FringePoints.parse) ?? FringePoints.first

    /// Takes new points from a shader's text. False when the text has none.
    func pasteTrial(_ text: String) -> Bool {
        guard let points = FringePoints.parse(text) else { return false }
        UserDefaults.standard.set(text, forKey: "fringeTrialText")
        trialPoints = points
        trialOn = true
        return true
    }

    /// Keeps the trial: its numbers become the values of their squares.
    func trialIntoSquares() {
        correction = FringePoints.put(trialPoints, into: correction)
        trialOn = false
    }

    /// The square being set, drawn on the glasses like the side.
    /// The square whose radial values are being set, drawn with the circles.
    @Published var guideRadial: Int? {
        didSet { if guideRadial != oldValue { DisplayCoordinator.shared.relayout() } }
    }

    enum FringeColour { case red, green, blue }
    enum Hidden: Int { case nothing = 0, red = 1, blue = 2 }
    enum ColourView: String, CaseIterable { case automatic, all, blue, red }

    /// What the glasses show while colours are being set. Green always stays, to compare with.
    @Published var colourView = ColourView.automatic {
        didSet {
            colourTimer?.cancel()
            switch colourView {
            case .automatic, .all: hiddenColour = .nothing
            case .blue: hiddenColour = .red
            case .red: hiddenColour = .blue
            }
        }
    }
    @Published private(set) var hiddenColour = Hidden.nothing {
        didSet { if hiddenColour != oldValue { lensChanged() } }
    }
    private var colourTimer: Task<Void, Never>?

    /// A value of this colour has been moved. The other one goes away until nothing has moved for a while.
    func setting(_ colour: FringeColour) {
        guard colourView == .automatic else { return }
        let next: Hidden = colour == .blue ? .red : colour == .red ? .blue : .nothing
        if hiddenColour != next { hiddenColour = next }
        colourTimer?.cancel()
        guard next != .nothing else { return }
        colourTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { self?.hiddenColour = .nothing }
        }
    }

    @Published var guideCell: Int? {
        didSet { if guideCell != oldValue { DisplayCoordinator.shared.relayout() } }
    }
    /// Lens correction and picture settings over whole web pages and the home screen.
    @Published var correctPages = true {
        didSet {
            scheduleSave()
            DisplayCoordinator.shared.relayout()
        }
    }
    /// Straightens and softens what the lenses do near their rim.
    @Published var lens = LensFit() {
        didSet {
            scheduleSave()
            lensChanged()
        }
    }
    @Published var grade = ColorGrade() { didSet { gradeChanged() } }
    @Published var lutAmount: Float = 1 { didSet { gradeChanged() } }
    @Published private(set) var lutName: String?
    private(set) var lut: CubeLUT?
    let table = TableBuilder()
    @Published var compare = CompareMode.off
    @Published var divider = 0.5
    @Published var holdingOriginal = false
    /// The glasses are in 3D mode, so a picture is drawn for each eye.
    @Published var glassesStereoOutput = false { didSet { DisplayCoordinator.shared.relayout() } }

    private static let depths: [Float] = [0.3, 0.5, 0.8]
    /// 1, 2 or 3: how deep the converted picture is.
    var depthLevel: Int { convert3D < 0.4 ? 1 : convert3D < 0.65 ? 2 : 3 }
    func nextDepth() { convert3D = Self.depths[depthLevel % 3] }

    /// The 3D button: fills the glasses with the video and draws it once per eye.
    func toggle3D() {
        let on = !glassesStereoOutput
        if on {
            if convert3D == 0 { convert3D = Self.depths[1] }
            if DisplayCoordinator.shared.content == .web {
                BrowserModel.shared.videoFill = true
            } else {
                enhancementOn = true
                if viewMode != .flat { setProjection(.flat) }
            }
        }
        glassesStereoOutput = on
        GlassesBar.shared.say(on ? .turnOn3D : .turnOff3D)
    }
    @Published var testPattern = 0 {
        didSet {
            DisplayCoordinator.shared.refresh()
            DisplayCoordinator.shared.relayout()
        }
    }
    @Published private(set) var profiles = ProfileLibrary()
    @Published private(set) var activeProfileID: String?
    @Published private(set) var tier = QualityTier.full

    private var defaults = ColorAdjustments()
    private var governor = PerformanceGovernor()
    private let debouncer = Debouncer()

    private init() {
        defer { restoreLUT() }
        #if DEBUG
        // Lets the Simulator check open each screen: -tab cinema
        switch UserDefaults.standard.string(forKey: "tab") {
        case "cinema": _tab = Published(initialValue: .cinema)
        case "picture": _tab = Published(initialValue: .enhance)
        case "tools": _tab = Published(initialValue: .more)
        default: break
        }
        #endif
        let own = correctionStore.load()
        if let own { _correction = Published(initialValue: own) }
        guard let saved = Storage.load(Saved.self, "settings.json") else { return }
        // Assign the wrappers directly so no observers run while the singletons are being built.
        defaults = saved.defaults
        _adjustments = Published(initialValue: saved.defaults)
        _screen = Published(initialValue: saved.screen)
        let kept: ChannelCorrection = saved.measured != true ? .beast
            : saved.turned == true ? saved.correction
            : (saved.zones == true ? saved.correction : saved.correction.setApart).reversed
        if own == nil {
            let first = saved.squares == true ? kept : kept.intoSquares
            _correction = Published(initialValue: first)
            correctionStore.save(first)
        }
        _correctPages = Published(initialValue: saved.squares == true ? saved.correctPages ?? true : true)
        _profiles = Published(initialValue: saved.profiles)
        _enhancementOn = Published(initialValue: saved.enhancementOn)
        if let value = saved.grade, value.isValid { _grade = Published(initialValue: value) }
        _lutAmount = Published(initialValue: saved.lutAmount ?? 1)
        _lutName = Published(initialValue: saved.lutName)
        if let value = saved.space, value.isValid { _space = Published(initialValue: value) }
        _sound = Published(initialValue: saved.sound ?? AudioSettings())
        _spatialAudio = Published(initialValue: saved.spatialAudio ?? true)
        _hud = Published(initialValue: saved.hud ?? false)
        _convert3D = Published(initialValue: saved.convert3D ?? 0)
        _superResolution = Published(initialValue: saved.superResolution ?? true)
        _detail = Published(initialValue: saved.detail ?? 0.6)
        _lens = Published(initialValue: (saved.lens ?? LensFit()).repaired)
        _keepFilm = Published(initialValue: saved.keepFilm ?? true)
        _breakReminders = Published(initialValue: saved.breakReminders ?? false)
    }

    // MARK: Theatre and 360

    /// The open video's own projection wins over the room setting.
    var viewMode: ViewMode {
        if let projection = PlayerEngine.shared.video?.projection, projection != .flat { return projection }
        return space.mode
    }

    /// Rooms and spheres are drawn by our renderer even with enhancement off.
    var needsRenderer: Bool {
        enhancementOn || viewMode != .flat || trialOn || !correction.isOff || lens.edge != 0
            || hiddenColour != .nothing
    }
    private var hadRenderer = true

    /// The lens is corrected with the picture settings off as well, and that needs our own drawing.
    private func lensChanged() {
        if needsRenderer != hadRenderer {
            hadRenderer = needsRenderer
            PlayerEngine.shared.setEnhancement(needsRenderer)
            DisplayCoordinator.shared.refresh()
        }
        DisplayCoordinator.shared.relayout()
    }

    private func spaceChanged() {
        scheduleSave()
        updateViewMode()
    }

    func updateViewMode() {
        MotionLook.shared.setFollowing(space.followPhone && viewMode != .flat)
        PlayerEngine.shared.setEnhancement(needsRenderer)
        DisplayCoordinator.shared.refresh()
    }

    func setProjection(_ mode: ViewMode) {
        PlayerEngine.shared.changeVideo { $0.projection = mode == .flat ? nil : mode }
        MotionLook.shared.recenter()
        updateViewMode()
    }

    // MARK: Colour grading and LUT

    private static var lutFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("imported.cube")
    }

    private func restoreLUT() {
        if lutName != nil, let text = try? String(contentsOf: Self.lutFile, encoding: .utf8) {
            lut = try? CubeLUT.parse(text)
        }
        if lut == nil { lutName = nil }
        table.rebuild(grade: grade, lut: lut, amount: lutAmount)
    }

    private func gradeChanged() {
        table.rebuild(grade: grade, lut: lut, amount: lutAmount)
        scheduleSave()
    }

    func importLUT(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let text = try String(contentsOf: url, encoding: .utf8)
        lut = try CubeLUT.parse(text)
        try? FileManager.default.createDirectory(at: Self.lutFile.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try text.write(to: Self.lutFile, atomically: true, encoding: .utf8)
        lutName = url.deletingPathExtension().lastPathComponent
        gradeChanged()
    }

    func removeLUT() {
        lut = nil
        lutName = nil
        try? FileManager.default.removeItem(at: Self.lutFile)
        gradeChanged()
    }

    private func adjustmentsChanged() {
        if PlayerEngine.shared.video?.adjustments == nil { defaults = adjustments }
        scheduleSave()
    }

    func videoOpened(_ video: LibraryVideo) {
        adjustments = video.adjustments ?? defaults
        DisplayCoordinator.shared.leaveHome()
    }

    private let correctionStore = CorrectionStore(folder: Storage.folder)
    private let correctionQueue = DispatchQueue(label: "nebula.correction", qos: .userInitiated)
    /// Whether the file really holds the values on screen. It is read back after every write.
    @Published private(set) var correctionSaved = true

    /// Every change goes to its own file at once.
    private func keepCorrection() {
        let value = correction, store = correctionStore
        correctionQueue.async {
            let done = store.save(value)
            Task { @MainActor in
                let me = AppModel.shared
                if me.correction == value, me.correctionSaved != done { me.correctionSaved = done }
            }
        }
    }

    func keepCorrectionCopy() -> Bool { correctionStore.keepCopy(correction) }
    var hasCorrectionCopy: Bool { correctionStore.loadCopy() != nil }
    func restoreCorrectionCopy() {
        if let copy = correctionStore.loadCopy() { correction = copy }
    }

    private func scheduleSave() {
        debouncer.schedule { [weak self] in self?.saveNow() }
    }

    func saveNow() {
        correctionQueue.sync {}   // the last change is in its file before the app goes away
        Storage.save(Saved(defaults: defaults, screen: screen, correction: correction,
                           profiles: profiles, enhancementOn: enhancementOn,
                           grade: grade, lutName: lutName, lutAmount: lutAmount, space: space,
                           sound: sound, spatialAudio: spatialAudio, hud: hud,
                           breakReminders: breakReminders, convert3D: convert3D,
                           superResolution: superResolution, detail: detail, lens: lens, correctPages: correctPages, measured: true, zones: true, turned: true, squares: true, keepFilm: keepFilm), "settings.json")
    }

    // MARK: Profiles

    func startMovieExperience() {
        enhancementOn = true
        screen.ambient = max(screen.ambient, 0.5)
        SceneAnalyzer.shared.autoDirector = true
        SubtitleEngine.shared.shown = true
        tab = .cinema
    }

    func apply(_ profile: Profile) {
        SceneAnalyzer.shared.picked(profile: profile.id)
        activeProfileID = profile.id
        adjustments = profile.adjustments
        if let saved = profile.grade, saved.isValid {
            grade = saved
        } else if !profile.isBuiltIn || !grade.isNeutral {
            grade = ColorGrade()
        }
        enhancementOn = true
    }

    func saveProfile(named name: String) {
        activeProfileID = profiles.add(name: name, adjustments: adjustments,
                                       grade: grade.isNeutral ? nil : grade).id
        scheduleSave()
    }

    func updateActiveProfile() {
        guard let activeProfileID else { return }
        profiles.update(id: activeProfileID, adjustments: adjustments,
                        grade: grade.isNeutral ? nil : grade)
        scheduleSave()
    }

    func duplicateActiveProfile() {
        guard let id = activeProfileID, let copy = profiles.duplicate(id: id) else { return }
        activeProfileID = copy.id
        scheduleSave()
    }

    func deleteActiveProfile() {
        guard let id = activeProfileID else { return }
        profiles.delete(id: id)
        activeProfileID = nil
        scheduleSave()
    }

    func importProfile(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        apply(try profiles.importProfile(Data(contentsOf: url)))
    }

    func exportActiveProfile() -> URL? {
        guard let id = activeProfileID, let data = try? profiles.export(id: id) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nebula-profile.json")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: Rendering

    func recordFrame(gpuMilliseconds: Double, budgetMilliseconds: Double) {
        let info = ProcessInfo.processInfo
        let thermal: ThermalLevel
        switch info.thermalState {
        case .nominal: thermal = .nominal
        case .fair: thermal = .fair
        case .serious: thermal = .serious
        case .critical: thermal = .critical
        @unknown default: thermal = .serious
        }
        let next = governor.update(gpuMilliseconds: gpuMilliseconds, budgetMilliseconds: budgetMilliseconds,
                                   thermal: thermal, lowPower: info.isLowPowerModeEnabled)
        if next != tier { tier = next }
    }

    /// The chosen settings plus the detail that super resolution restores.
    func picture(_ base: ColorAdjustments) -> ColorAdjustments {
        guard superResolution, detail > 0 else { return base }
        var values = base
        values[.sharpness] = values.sharpness + detail * 0.8
        values[.clarity] = values.clarity + detail * 0.18
        return values
    }

    /// The lens throws blue further out than the other colours, which leaves a blue line around bright
    /// pictures. Drawing blue a little further in brings it back, and a thin fade hides what is left.
    /// The ready-made strength in use, or nil when the sides were set by hand.
    var blueLevel: Float? {
        guard !correction.slidersOn else { return nil }
        return EdgeLevel.blue.map(\.value).first { level in
            zip(correction.cells, ChannelCorrection.beast.cells).allSatisfy { mine, beast in
                level == 0 ? mine.isOff : mine == beast.scaled(level / -2)
            }
        }
    }

    func removeBlueEdge(_ level: Float) {
        correction.cells = ChannelCorrection.beast.cells.map { $0.scaled(level / -2) }
        correction.slidersOn = false   // the squares count only without the sliders
        if level != 0, lens.fade == 0 { lens.fade = 0.012 }
    }

    func reportUpscale(_ text: String) {
        if text != upscaled { upscaled = text }
    }

    /// The colours of pages follow the picture settings only when those are meant for the web too.
    private var pagesHaveLook: Bool { enhancementOn && BrowserModel.shared.lookOnWeb }

    /// Whether pages and the home screen need any work at all.
    var pagesNeedWork: Bool {
        guard correctPages else { return false }
        if lens.edge != 0 || !fringe.isOff || hiddenColour != .nothing { return true }
        return pagesHaveLook && (table.texture != nil || adjustments != ColorAdjustments())
    }

    /// Settings for pages: everything for the lens and the colours, without what only repairs video.
    func pageParams() -> NXParams {
        var p = shaderParams(plain: pagesHaveLook ? adjustments : ColorAdjustments())
        if !pagesHaveLook { p.useLUT = 0 }
        p.sharpness = min(p.sharpness, 0.4)
        p.denoise = 0
        p.deblock = 0
        p.faceDetail = 0
        p.grain = 0
        p.halation = 0
        p.shiftX = 0
        p.shiftY = 0
        p.zoom = 0
        p.curvature = 0
        p.ambient = 0
        p.compareMode = 0
        return p
    }

    func shaderParams(plain: ColorAdjustments? = nil) -> NXParams {
        let directed = SceneDirector.apply(SceneAnalyzer.shared.offsets, to: adjustments)
        let values = plain ?? (enhancementOn ? tier.apply(to: picture(directed)) : ColorAdjustments())
        var p = NXParams()
        p.exposure = values.exposure
        p.brightness = values.brightness
        p.contrast = values.contrast
        p.saturation = values.saturation
        p.vibrance = values.vibrance
        p.temperature = values.temperature
        p.tint = values.tint
        p.highlights = values.highlights
        p.shadows = values.shadows
        p.whites = values.whites
        p.blacks = values.blacks
        p.gamma = values.gamma
        p.hue = values.hue
        p.sharpness = values.sharpness
        p.denoise = values.denoise
        p.clarity = values.clarity
        p.deblock = values.deblock
        p.faceDetail = values.faceDetail
        p.grain = values.grain
        p.vignette = values.vignette
        p.halation = values.halation
        if enhancementOn && table.texture != nil {
            p.useLUT = 1
            p.lutSize = Float(TableBuilder.size)
        }
        if enhancementOn && SceneAnalyzer.shared.stabilise {
            p.shiftX = Float(SceneAnalyzer.shared.shift.x)
            p.shiftY = Float(SceneAnalyzer.shared.shift.y)
            p.zoom = 1.06
        }
        p.curvature = Float(screen.curvature)
        p.ambient = Float(screen.ambient)
        p.lensEdge = lens.edge
        p.lensStart = lens.start
        let fringe = self.fringe
        p.redX = fringe.redX
        p.redY = fringe.redY
        p.blueX = fringe.blueX
        p.blueY = fringe.blueY
        let n = fringe.numbers
        p.roundBlend = n[0]
        p.fringeDark = n[1]
        p.fringeBright = n[2]
        p.lensAtX = n[3]
        p.lensAtY = n[4]
        p.cellBlend = n[5]
        p.cellQuiet = n[6]
        p.hasCells = n[7]
        p.lensTall = n[8]
        p.ringEnd1 = n[9]
        p.ringEnd2 = n[10]
        p.ringEnd3 = n[11]
        p.ring1 = n[12]
        p.ring2 = n[13]
        p.ring3 = n[14]
        p.ring4 = n[15]
        p.ringStep = n[16]
        p.hasRounds = n[17]
        p.hasOwn = n[18]
        p.hasSliders = n[19]
        p.hideColour = Float(hiddenColour.rawValue)
        if holdingOriginal {
            p.compareMode = 3
        } else if compare == .vertical || compare == .horizontal {
            p.compareMode = Float(compare.rawValue)
        }
        p.divider = Float(divider)
        return p
    }
}

extension ChannelCorrection {
    /// Judged by eye on a VITURE Beast: blue goes outwards and red, less, inwards at the sides and the
    /// bottom, and nothing moves at the top. The other way round was tried first and looked wrong.
    static let beast: ChannelCorrection = {
        var value = ChannelCorrection()
        value.sides = ChannelCorrection.sides(blueInner: -1, blueEdge: -2, redInner: 1, redEdge: 0.4, lessAtTop: 1)
        return value.reversed.intoSquares
    }()

    /// As seen on the glasses: with one strength everywhere, blue went too far in on the inner part, and red
    /// too far out at the edge. The other two were right.
    var setApart: ChannelCorrection {
        var value = self
        for side in Side.allCases {
            value[side].blueInner *= 0.5
            value[side].redEdge *= 0.4
        }
        return value
    }
}
