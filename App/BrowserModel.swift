import Combine
import NebulaCore
import UIKit
import WebKit

/// Owns the streaming hub's tabs. Web content, including DRM playback, stays inside WebKit;
/// the app never reads video frames from these views.
@MainActor
final class BrowserModel: NSObject, ObservableObject {
    static let shared = BrowserModel()
    private static let liveViewLimit = 6
    private static let desktopAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    enum PointerStyle: String, CaseIterable, Identifiable {
        case arrow, dot
        var id: String { rawValue }
    }

    enum PointerKind: String { case arrow, link, text }

    /// What the page reports about its main video, measured and not assumed.
    struct VideoStatus: Equatable {
        enum Mode: String { case none, off, gpu, css, protected }
        var mode = Mode.none
        var from = ""
        var to = ""
    }

    private struct Preferences: Codable {
        var zoom: Double
        var desktopSite: Bool
        var pointerSize: Double
        var pointerSpeed: Double
        var pointerStyle: String
        var blockAds: Bool
        var lookOnWeb: Bool
    }

    @Published private(set) var state: BrowserState
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isLoading = false
    @Published private(set) var videoStatus = VideoStatus()
    /// Frames a second of the web video: drawn on the glasses, and in the video itself. Counted in the page.
    struct FrameRate: Equatable {
        var shown: Int
        var source: Int
    }
    @Published private(set) var frameRate: FrameRate?
    @Published var pendingExternalURL: URL?
    /// Computer versions of websites, used while the glasses are connected.
    @Published var desktopSite = true { didSet { savePreferences(); prepare(current); current.reload() } }
    /// 1 shows a page as wide as on a normal computer screen, whatever the display's scale is.
    @Published var zoom = 1.0 { didSet { savePreferences(); DisplayCoordinator.shared.relayout() } }
    @Published var dim = 0.0 { didSet { DisplayCoordinator.shared.relayout() } }
    @Published var pointerSize = 1.0 { didSet { savePreferences(); DisplayCoordinator.shared.relayout() } }
    @Published var pointerSpeed = 1.5 { didSet { savePreferences() } }
    @Published var pointerStyle = PointerStyle.arrow { didSet { savePreferences(); DisplayCoordinator.shared.relayout() } }
    @Published var blockAds = true { didSet { savePreferences(); applyBlocklist() } }
    /// Position across the whole screen, 0...1. Not published: it changes with every touch.
    private(set) var cursor = CGPoint(x: 0.5, y: 0.5)
    private(set) var pointerKind = PointerKind.arrow
    /// The keyboard is open and types into the page on the glasses.
    @Published var typing = false
    /// The page's biggest video fills the screen.
    @Published var videoFill = false {
        didSet {
            // Pages cannot be drawn once per eye, so 3D ends with the full-screen video.
            if oldValue, !videoFill, onGlasses, AppModel.shared.glassesStereoOutput {
                AppModel.shared.glassesStereoOutput = false
                GlassesBar.shared.say(.turnOff3D)
            }
            pushState()
            DisplayCoordinator.shared.relayout()
        }
    }
    /// Picture settings also apply to videos in web pages.
    @Published var lookOnWeb = true { didSet { savePreferences(); pushState() } }
    @Published var showingSettings = false
    private var onGlasses = false

    private let scripts = WKUserContentController()
    private var lookWatch: AnyCancellable?
    private var heatWatch: AnyCancellable?
    private var blocklist: WKContentRuleList?
    /// Frames inside each page, for players that sit in another site's frame.
    private var frames: [ObjectIdentifier: [WKFrameInfo]] = [:]
    private var lastHover = Date.distantPast
    private let installer = Debouncer()

    private var views: [UUID: WKWebView] = [:]
    private var recentlyUsed: [UUID] = []
    private var observers: [UUID: [NSKeyValueObservation]] = [:]
    private let debouncer = Debouncer()

    private override init() {
        var saved = Storage.load(BrowserState.self, "browser.json") ?? BrowserState()
        saved.repair()
        _state = Published(initialValue: saved)
        if let kept = Storage.load(Preferences.self, "browser-settings.json") {
            _zoom = Published(initialValue: min(max(kept.zoom, 0.4), 3))
            _desktopSite = Published(initialValue: kept.desktopSite)
            _pointerSize = Published(initialValue: min(max(kept.pointerSize, 0.5), 2))
            _pointerSpeed = Published(initialValue: min(max(kept.pointerSpeed, 0.5), 4))
            _pointerStyle = Published(initialValue: PointerStyle(rawValue: kept.pointerStyle) ?? .arrow)
            _blockAds = Published(initialValue: kept.blockAds)
            _lookOnWeb = Published(initialValue: kept.lookOnWeb)
        }
        super.init()
        compileBlocklist()
    }

    private func savePreferences() {
        Storage.save(Preferences(zoom: zoom, desktopSite: desktopSite, pointerSize: pointerSize,
                                 pointerSpeed: pointerSpeed, pointerStyle: pointerStyle.rawValue,
                                 blockAds: blockAds, lookOnWeb: lookOnWeb), "browser-settings.json")
    }

    // MARK: Ads and trackers

    private func compileBlocklist() {
        guard let url = Bundle.main.url(forResource: "blocklist", withExtension: "json"),
              let rules = try? String(contentsOf: url, encoding: .utf8) else { return }
        WKContentRuleListStore.default()?.compileContentRuleList(
            forIdentifier: "nebula-blocklist", encodedContentRuleList: rules) { [weak self] list, _ in
            Task { @MainActor in
                self?.blocklist = list
                self?.applyBlocklist()
            }
        }
    }

    private func applyBlocklist() {
        guard let blocklist else { return }
        scripts.remove(blocklist)
        if blockAds { scripts.add(blocklist) }
    }

    /// The computer version is for the big screen; on the iPhone alone pages use their phone version.
    private var wantsDesktop: Bool { desktopSite && DisplayCoordinator.shared.info != nil }

    private func prepare(_ web: WKWebView) {
        let agent = wantsDesktop ? Self.desktopAgent : nil
        if web.customUserAgent != agent { web.customUserAgent = agent }
    }

    // MARK: Web views

    var current: WKWebView { view(for: state.selectedID) }

    /// Creates the tab's web view on demand. Only a few are kept alive to save memory.
    func view(for id: UUID, configuration: WKWebViewConfiguration? = nil) -> WKWebView {
        recentlyUsed.removeAll { $0 == id }
        recentlyUsed.append(id)
        if let existing = views[id] { return existing }

        let web = WKWebView(frame: .zero, configuration: configuration ?? makeConfiguration())
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        prepare(web)
        views[id] = web
        observers[id] = [
            web.observe(\.url) { [weak self] _, _ in Task { @MainActor in self?.sync(id) } },
            web.observe(\.title) { [weak self] _, _ in Task { @MainActor in self?.sync(id) } },
            web.observe(\.isLoading) { [weak self] _, _ in Task { @MainActor in self?.sync(id) } },
            web.observe(\.canGoBack) { [weak self] _, _ in Task { @MainActor in self?.sync(id) } },
            web.observe(\.canGoForward) { [weak self] _, _ in Task { @MainActor in self?.sync(id) } }
        ]
        // A popup's configuration means WebKit loads the page itself.
        if configuration == nil, let url = state.tabs.first(where: { $0.id == id })?.url {
            web.load(URLRequest(url: url))
        }
        trim()
        return web
    }

    private func makeConfiguration() -> WKWebViewConfiguration {
        if lookWatch == nil {
            scripts.add(MessageProxy(self), contentWorld: .page, name: "nebula")
            installScripts()
            lookWatch = AppModel.shared.objectWillChange
                .throttle(for: .milliseconds(80), scheduler: RunLoop.main, latest: true)
                .sink { [weak self] _ in self?.pushState() }
            heatWatch = NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.pushState() }
        }
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = scripts
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true
        return configuration
    }

    // MARK: Page script

    private struct LookKey: Equatable {
        var values: ColorAdjustments
        var grade: ColorGrade
        var lut: String?
        var amount: Float
    }
    private var lookKey: LookKey?
    private var lookData = ""

    /// Building the table takes a few milliseconds, so it is kept until a colour setting changes.
    private func look(_ values: ColorAdjustments) -> String {
        let model = AppModel.shared
        let key = LookKey(values: values, grade: model.grade, lut: model.lutName, amount: model.lutAmount)
        if key != lookKey {
            lookKey = key
            lookData = WebLook.table(values, grade: model.grade, lut: model.lut, lutAmount: model.lutAmount)?
                .base64EncodedString() ?? ""
        }
        return lookData
    }

    private var pageState: WebScript.State {
        let model = AppModel.shared
        var state = WebScript.State(external: onGlasses, fill: videoFill)
        if onGlasses {
            state.lensEdge = videoFill ? model.lens.edge : 0
            if DisplayCoordinator.shared.videoInPicture { state.css = "" }
            state.lensStart = model.lens.start
            let fringe = model.fringe
            state.fringe = fringe.isOff ? [] : fringe.numbers
            state.cells = fringe.isOff ? [] : fringe.cellNumbers
            state.hide = model.hiddenColour.rawValue
            if videoFill, model.glassesStereoOutput, let screen = DisplayCoordinator.shared.info {
                state.stereo = max(model.convert3D, 0.01)
                state.stereoSize = model.screen.size
                state.screenW = screen.width
                state.screenH = screen.height
            }
            state.lensSpan = Double(webArea.width)
            state.lensX = Double(webArea.midX * 2 - 1)
            state.lensY = Double(webArea.midY)
        }
        guard lookOnWeb && model.enhancementOn else { return state }
        let heat = ProcessInfo.processInfo.thermalState
        let values = model.picture(model.adjustments)
        state.css = WebLook.filter(values)
        state.look = look(values)
        state.upscale = model.superResolution && heat != .critical
        state.maxEdge = heat == .serious || heat == .critical ? 1280 : 1920
        state.sharpness = values.sharpness
        state.denoise = values.denoise
        state.deblock = values.deblock
        state.clarity = values.clarity
        state.vignette = values.vignette
        state.grain = values.grain
        state.halation = values.halation
        state.compare = model.compare == .vertical || model.compare == .horizontal ? model.compare.rawValue : 0
        state.divider = (model.divider * 1000).rounded() / 1000
        state.original = model.holdingOriginal
        return state
    }

    /// Where the pages are on the glasses, in screen widths; y is measured from the middle, in half widths.
    private var webArea = CGRect(x: 0, y: 0, width: 1, height: 0)

    func placed(in area: CGRect) {
        guard area != webArea else { return }
        webArea = area
        pushState()
    }

    /// A page that ends up wider than its window would be cut off at one side, so it is scaled to fit.
    /// Not when the person enlarged it on purpose.
    func fit(_ web: WKWebView) {
        let scroll = web.scrollView
        guard onGlasses, zoom <= 1, scroll.bounds.width > 0,
              scroll.contentSize.width > scroll.bounds.width * 1.01 else { return }
        let wanted = max(scroll.zoomScale * scroll.bounds.width / scroll.contentSize.width, scroll.minimumZoomScale)
        guard wanted < scroll.zoomScale * 0.995 else { return }
        scroll.setZoomScale(wanted, animated: false)
        scroll.contentOffset.x = 0
    }

    private func fitSoon(_ web: WKWebView) {
        Task { @MainActor [weak self, weak web] in
            for delay in [0.3, 1.5] {
                try? await Task.sleep(for: .seconds(delay))
                guard let self, let web else { return }
                self.fit(web)
            }
        }
    }

    private var lastState: WebScript.State?

    private func installScripts() {
        scripts.removeAllUserScripts()
        func add(_ source: String, _ time: WKUserScriptInjectionTime, _ world: WKContentWorld) {
            scripts.addUserScript(WKUserScript(source: source, injectionTime: time, forMainFrameOnly: false, in: world))
        }
        let state = pageState
        add(WebScript.initial(state), .atDocumentStart, .page)
        add(WebScript.page, .atDocumentStart, .page)
        add(WebScript.apply(state), .atDocumentEnd, .page)
        // Clicks and typing run where pages cannot see or call them.
        add(WebScript.input, .atDocumentStart, .defaultClient)
    }

    /// Sends the current state to open pages at once, and to pages loaded later.
    func pushState() {
        let state = pageState
        guard state != lastState else { return }
        lastState = state
        let script = WebScript.apply(state)
        for web in views.values { runEverywhere(script, in: web) }
        installer.schedule { [weak self] in self?.installScripts() }
    }

    /// The middle of the lens has moved. A short message instead of the whole state.
    func look(at offset: SIMD2<Float>) {
        guard onGlasses, DisplayCoordinator.shared.content == .web else { return }
        runEverywhere("window.__nx && window.__nx.look && window.__nx.look(\(offset.x), \(offset.y)); true", in: current)
    }

    private func runEverywhere(_ script: String, in web: WKWebView) {
        web.evaluateJavaScript(script, in: nil, in: .page, completionHandler: nil)
        for frame in frames[ObjectIdentifier(web)] ?? [] {
            web.evaluateJavaScript(script, in: frame, in: .page, completionHandler: nil)
        }
    }

    func setOnGlasses(_ value: Bool) {
        guard value != onGlasses else { return }
        onGlasses = value
        if !value {
            endTouch()
            endReach()
        }
        defer { if value { watchForButtons() } }
        if !value { videoFill = false }
        pushState()
    }

    fileprivate func received(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
        switch kind {
        case "depth":
            guard AppModel.shared.glassesStereoOutput, videoFill, message.webView === views[state.selectedID],
                  let web = message.webView, let text = body["picture"] as? String, text.count < 400_000,
                  let width = body["w"] as? Int, let height = body["h"] as? Int, (1...512).contains(width), (1...512).contains(height),
                  let picture = Data(base64Encoded: text) else { return }
            let frame = message.frameInfo
            Task { @MainActor in
                guard let map = await DepthEstimator.shared.estimate(pixels: picture, width: width, height: height) else { return }
                let script = "window.__nx && window.__nx.depth('\(map.values.base64EncodedString())', \(map.width), \(map.height)); true"
                web.evaluateJavaScript(script, in: frame, in: .page, completionHandler: nil)
            }
        case "rate":
            guard message.webView === views[state.selectedID], let shown = body["shown"] as? Int,
                  let source = body["source"] as? Int else { return }
            let next = FrameRate(shown: shown, source: source)
            if next != frameRate { frameRate = next }
        case "place":
            guard message.frameInfo.isMainFrame, message.webView === views[state.selectedID] else { return }
            let parts = (body["at"] as? String ?? "").split(separator: ",").compactMap { Double($0) }.filter(\.isFinite)
            DisplayCoordinator.shared.videoPlace = parts.count == 4
                ? CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3]) : nil
        case "fill": videoFill = true
        case "unfill": videoFill = false
        case "frame":
            guard let web = message.webView, !message.frameInfo.isMainFrame else { return }
            frames[ObjectIdentifier(web), default: []].append(message.frameInfo)
            // The page may have changed settings since its scripts were installed.
            web.evaluateJavaScript(WebScript.apply(pageState), in: message.frameInfo, in: .page, completionHandler: nil)
        case "video":
            guard message.webView === views[state.selectedID] else { return }
            let mode = VideoStatus.Mode(rawValue: body["mode"] as? String ?? "") ?? .none
            // The page itself has no say when the player is in one of its frames.
            if message.frameInfo.isMainFrame, mode == .none, let web = message.webView,
               !(frames[ObjectIdentifier(web)] ?? []).isEmpty, videoStatus.mode != .none { return }
            if !message.frameInfo.isMainFrame, mode == .none { return }
            // Without its frames the video would only be stretched across both eyes.
            if mode == .css || mode == .protected, videoFill, AppModel.shared.glassesStereoOutput {
                AppModel.shared.glassesStereoOutput = false
                GlassesBar.shared.say(.no3D)
            }
            let changed = videoStatus.mode != mode
            videoStatus = VideoStatus(mode: mode, from: body["from"] as? String ?? "", to: body["to"] as? String ?? "")
            if changed { DisplayCoordinator.shared.relayout() }
        default: break
        }
    }

    private func trim() {
        var keep = Set(state.paneTabs().map(\.id))
        keep.insert(state.selectedID)
        while views.count > Self.liveViewLimit, let victim = recentlyUsed.first(where: { !keep.contains($0) }) {
            discard(victim)
        }
    }

    private func discard(_ id: UUID) {
        observers[id] = nil
        if let web = views[id] { frames[ObjectIdentifier(web)] = nil }
        views[id]?.stopLoading()
        views[id]?.removeFromSuperview()
        views[id] = nil
        recentlyUsed.removeAll { $0 == id }
    }

    private func sync(_ id: UUID) {
        guard let web = views[id] else { return }
        state.update(tab: id, url: web.url, title: web.title)
        if id == state.selectedID { refreshNavigation() }
        if !web.isLoading { fitSoon(web) }
        if !web.isLoading, let url = web.url, let title = web.title, !title.isEmpty {
            state.recordVisit(url: url, title: title)
        }
        scheduleSave()
    }

    private func refreshNavigation() {
        let web = views[state.selectedID]
        canGoBack = web?.canGoBack ?? false
        canGoForward = web?.canGoForward ?? false
        isLoading = web?.isLoading ?? false
    }

    private func changed() {
        DisplayCoordinator.shared.videoPlace = nil
        videoStatus = VideoStatus()
        frameRate = nil
        refreshNavigation()
        trim()
        scheduleSave()
        DisplayCoordinator.shared.relayout()
    }

    private func scheduleSave() {
        debouncer.schedule { [weak self] in self?.saveNow() }
    }

    func saveNow() { Storage.save(state, "browser.json") }

    // MARK: Tabs, bookmarks, workspaces

    func load(_ input: String) {
        if let url = AddressResolver.resolve(input) { open(url) }
    }

    /// Goes back to the app's open page, or opens it.
    func openApp(_ app: WebApp) {
        if let tab = state.tabs.first(where: { AppShelf.site($0.url) == AppShelf.site(app.url) }) {
            AppShelf.shared.used(app.url)
            select(tab.id)
        } else {
            open(app.url, inNewTab: true)
        }
    }

    func open(_ url: URL, inNewTab: Bool = false) {
        AppShelf.shared.used(url)
        if inNewTab && state.selected.url != nil {
            pauseSelected()
            state.newTab(url: url)
        } else {
            prepare(current)
            current.load(URLRequest(url: url))
            state.update(tab: state.selectedID, url: url, title: nil)
        }
        changed()
    }

    func newTab() {
        pauseSelected()
        state.newTab()
        changed()
    }

    func select(_ id: UUID) {
        endReach()
        if id != state.selectedID && state.layout == .single { pauseSelected() }
        state.select(id)
        changed()
    }

    /// The open page before or after this one, round and round.
    func turnPage(_ step: Int) {
        let tabs = state.tabs
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == state.selectedID }) else { return }
        select(tabs[(index + step + tabs.count) % tabs.count].id)
    }

    /// Closes a page from the glasses; after the last one the home screen comes.
    func closePage(_ id: UUID) {
        close(id)
        if state.tabs.allSatisfy({ $0.url == nil }) { DisplayCoordinator.shared.showHome = true }
    }

    func close(_ id: UUID) {
        endReach()
        discard(id)
        state.close(id)
        changed()
    }

    private func pauseSelected() {
        views[state.selectedID]?.pauseAllMediaPlayback(completionHandler: nil)
    }

    func setLayout(_ layout: PaneLayout) {
        state.layout = layout
        changed()
    }

    func toggleBookmark() {
        guard let url = state.selected.url else { return }
        state.toggleBookmark(url: url, title: state.selected.title)
        scheduleSave()
    }

    func removeBookmark(_ page: SavedPage) {
        state.toggleBookmark(url: page.url, title: page.title)
        scheduleSave()
    }

    func saveWorkspace(named name: String) {
        state.saveWorkspace(name: name)
        scheduleSave()
    }

    func openWorkspace(_ id: UUID) {
        for tab in Array(views.keys) { discard(tab) }
        state.openWorkspace(id)
        changed()
    }

    func deleteWorkspace(_ id: UUID) {
        state.deleteWorkspace(id)
        scheduleSave()
    }

    func clearBrowsingData() {
        for tab in Array(views.keys) { discard(tab) }
        state.clearSession()
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                modifiedSince: .distantPast) {}
        changed()
    }

    // MARK: Navigation and remote control

    func goBack() { current.goBack() }
    func goForward() { current.goForward() }
    func reload() { current.reload() }

    /// Opens the service's own app when installed, otherwise the default browser.
    func openOutside(_ url: URL) {
        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { opened in
            if !opened { UIApplication.shared.open(url) }
        }
    }

    private func command(_ call: String) {
        // The page passes it on when its main video is inside a frame.
        current.evaluateJavaScript("window.__nx && window.__nx.\(call); true", in: nil, in: .page, completionHandler: nil)
    }

    /// "playing", "paused", or empty when the page has no video of a real size.
    func mainVideo(_ reply: @escaping (String) -> Void) {
        current.evaluateJavaScript("window.__nx ? window.__nx.main() : ''", in: nil, in: .page) { result in
            if case .success(let value) = result { reply(value as? String ?? "") } else { reply("") }
        }
    }

    /// Picture in picture: the video floats over the iPhone's other apps, and iOS mirrors both to the glasses.
    func floatVideo() { command("float()") }

    func playPause() { command("playPause()") }
    func skip(_ seconds: Int) { command("skip(\(seconds))") }
    func toggleMute() { command("mute()") }
    func setSpeed(_ rate: Double) { command("speed(\(rate))") }

    // MARK: Pointer and keyboard

    /// The home screen on the glasses, while it has the pointer and the keyboard.
    private var home: GlassesHome? { DisplayCoordinator.shared.content == .home ? GlassesHome.shared : nil }

    /// What the pointer is on. Straightening the rim moves the page a little under the pointer there.
    private var aim: CGPoint { DisplayCoordinator.shared.aim(cursor) }

    /// The page under the pointer, and the pointer's place inside it.
    private func target() -> (id: UUID, point: CGPoint)? {
        if videoFill { return (state.selectedID, cursor) }
        let areas = state.layout.frames(in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let aim = self.aim
        for (tab, area) in zip(state.paneTabs(), areas) where area.contains(aim) {
            return (tab.id, CGPoint(x: (aim.x - area.minX) / area.width, y: (aim.y - area.minY) / area.height))
        }
        return nil
    }

    private func input(_ function: String, _ arguments: [Any] = [], in web: WKWebView, frame: WKFrameInfo? = nil,
                       reply: ((String) -> Void)? = nil) {
        guard let data = try? JSONSerialization.data(withJSONObject: arguments) else { return }
        let list = String(decoding: data, as: UTF8.self)
        // Always gives back text; WebKit does not accept "undefined" here.
        let script = "(() => { const r = window.__nxInput ? window.__nxInput.\(function)(...\(list)) : ''; return typeof r === 'string' ? r : ''; })()"
        web.evaluateJavaScript(script, in: frame, in: .defaultClient) { result in
            switch result {
            case .success(let value): reply?(value as? String ?? "")
            case .failure: reply?("")
            }
        }
    }

    private struct FrameHit: Decodable {
        var src: String
        var x: Double
        var y: Double
    }

    /// Runs a pointer action, following it into other sites' frames.
    private func point(_ function: String, _ point: CGPoint, extra: [Double] = [], in web: WKWebView,
                       frame: WKFrameInfo? = nil, depth: Int = 0, reply: @escaping (String) -> Void) {
        input(function, [Double(point.x), Double(point.y)] + extra, in: web, frame: frame) { [weak self] answer in
            guard let self, depth < 3, answer.hasPrefix("{"),
                  let hit = try? JSONDecoder().decode(FrameHit.self, from: Data(answer.utf8)) else {
                reply(answer)
                return
            }
            let known = self.frames[ObjectIdentifier(web)] ?? []
            let host = URL(string: hit.src)?.host
            let inner = known.last { $0.request.url?.absoluteString == hit.src }
                ?? known.last { host != nil && $0.securityOrigin.host == host }
            guard let inner else { return }
            self.point(function, CGPoint(x: hit.x, y: hit.y), extra: extra, in: web, frame: inner,
                       depth: depth + 1, reply: reply)
        }
    }

    /// Moves by finger distance in points; quick movements go further, as on a laptop.
    func moveCursor(dx: CGFloat, dy: CGFloat) {
        let distance = hypot(dx, dy)
        let gain = CGFloat(pointerSpeed) * (0.8 + min(distance / 14, 1.6)) / 1000
        cursor = CGPoint(x: min(max(cursor.x + dx * gain, 0), 0.999), y: min(max(cursor.y + dy * gain * 1.6, 0), 0.999))
        if let home { pointerKind = home.move(to: aim) ? .link : .arrow }
        DisplayCoordinator.shared.pointerMoved()
        LensCentre.shared.pointer(at: SIMD2(Float(cursor.x * 2 - 1), Float(cursor.y * 2 - 1) * DisplayCoordinator.shared.tall))
        guard home == nil else {
            endReach()
            return
        }
        if GlassesBar.shared.move(to: aim) {
            endReach()
            if pointerKind != .arrow { pointerKind = .arrow }
            return
        }
        guard DisplayCoordinator.shared.content == .web else { return }
        hoverLater?.cancel()
        guard Date().timeIntervalSince(lastHover) > 0.05 else {
            // The place where the pointer comes to rest counts too.
            hoverLater = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(55))
                if !Task.isCancelled { self?.hover() }
            }
            return
        }
        hover()
    }

    private func hover() {
        guard home == nil, DisplayCoordinator.shared.content == .web, let target = target(),
              let web = views[target.id] else { return }
        lastHover = Date()
        point("move", target.point, in: web) { [weak self] answer in
            guard let self else { return }
            self.finger(answer == "finger", moved: true)
            let kind = answer == "finger" ? .link : PointerKind(rawValue: answer) ?? .arrow
            if kind != self.pointerKind {
                self.pointerKind = kind
                DisplayCoordinator.shared.pointerMoved()
            }
        }
    }

    func click() {
        DisplayCoordinator.shared.poke()
        if let home {
            _ = home.move(to: aim)
            home.click()
            return
        }
        if GlassesBar.shared.isOverBar {
            GlassesBar.shared.map.click()
            return
        }
        let content = DisplayCoordinator.shared.content
        if content == .enhanced || content == .system {
            PlayerEngine.shared.togglePlay()
            return
        }
        if content == .web, videoFill, AppModel.shared.glassesStereoOutput {
            playPause()   // the page's own buttons are not shown in 3D
            return
        }
        guard content == .web, let target = target() else { return }
        if target.id != state.selectedID { select(target.id) }
        DisplayCoordinator.shared.pointerMoved()
        point("click", target.point, in: view(for: target.id)) { [weak self] answer in
            if answer == "text" { self?.typing = true }
            if answer == "touch", let self {
                // The page is ready for the finger from now on; this tap came a moment too early.
                self.restedOut = false
                self.finger(true, moved: false)
                if self.reaching { GlassesBar.shared.say(.pressAgain) } else { self.beginTouch() }
            }
        }
    }

    // MARK: Real touch

    /// While set, the page is on the iPhone at its glasses size, magnified around the pointer.
    struct Touch: Equatable {
        var size: CGSize
        var point: CGPoint
    }
    @Published private(set) var touch: Touch?

    /// Some buttons refuse the glasses' pointer because it is not a finger. This lends the page to the
    /// iPhone for one touch, without changing its layout; the glasses hold the last picture meanwhile.
    func beginTouch() {
        guard touch == nil, DisplayCoordinator.shared.content == .web, let target = target() else { return }
        if target.id != state.selectedID { select(target.id) }
        let web = view(for: target.id)
        let size = web.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        typing = false
        endReach()
        DisplayCoordinator.shared.freeze(web)
        AppModel.shared.tab = .home
        touch = Touch(size: size, point: CGPoint(x: target.point.x * size.width, y: target.point.y * size.height))
    }

    func endTouch() {
        guard touch != nil else { return }
        touch = nil
        current.transform = .identity
        DisplayCoordinator.shared.thaw()
    }

    // MARK: Finger on the trackpad

    /// True while the page lies, unseen, under the finger on the iPhone's trackpad. A tap there is then a
    /// real touch on the button that the pointer is on. The glasses hold the last picture meanwhile.
    private(set) var reaching = false
    private var hoverLater: Task<Void, Never>?
    private var reachEnds: Task<Void, Never>?
    private var watching: Task<Void, Never>?
    /// The page went back because no tap came; it is lent again once the pointer has moved.
    private var restedOut = false

    private func finger(_ wanted: Bool, moved: Bool) {
        if moved { restedOut = false }
        guard wanted, touch == nil, !restedOut, DisplayCoordinator.shared.content == .web, let target = target(),
              let web = views[target.id], let pad = PadView.current else {
            if !wanted, reaching { endReach() }
            return
        }
        let size = web.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let place = CGPoint(x: target.point.x * size.width, y: target.point.y * size.height)
        if reaching {
            pad.target = place
        } else {
            if target.id != state.selectedID { select(target.id) }
            DisplayCoordinator.shared.freeze(web)
            reaching = true
            pad.lend(web, size: size, target: place)
        }
        reachEnds?.cancel()
        reachEnds = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            self.restedOut = true
            self.endReach()
        }
    }

    /// The finger has touched the page; it gets a moment to react before it goes back.
    func reached() {
        reachEnds?.cancel()
        reachEnds = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { self?.endReach() }
        }
    }

    func endReach() {
        guard reaching else { return }
        reachEnds?.cancel()
        reaching = false
        PadView.giveBack()
        DisplayCoordinator.shared.thaw()
    }

    /// A button can also appear under a pointer that is not moving.
    private func watchForButtons() {
        guard watching == nil else { return }
        watching = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(600))
                guard let self, self.onGlasses else { break }
                guard self.home == nil, !self.reaching, !self.restedOut, self.touch == nil,
                      DisplayCoordinator.shared.content == .web, !GlassesBar.shared.isOverBar,
                      let target = self.target(), let web = self.views[target.id] else { continue }
                self.point("finger", target.point, in: web) { [weak self] answer in
                    if answer == "finger" { self?.finger(true, moved: false) }
                }
            }
            self?.watching = nil
        }
    }

    /// Scrolls whatever is under the pointer, by points.
    func scroll(dx: CGFloat, dy: CGFloat) {
        DisplayCoordinator.shared.poke()
        if let home {
            home.scroll(dy)
            return
        }
        guard DisplayCoordinator.shared.content == .web, let target = target(), let web = views[target.id] else { return }
        point("scroll", target.point, extra: [Double(dx), Double(dy)], in: web) { _ in }
    }

    private func toFocusedFrame(_ function: String, _ arguments: [Any] = []) {
        // Only the frame that holds the focused text box reacts.
        input(function, arguments, in: current)
        for frame in frames[ObjectIdentifier(current)] ?? [] { input(function, arguments, in: current, frame: frame) }
    }

    /// Types into the focused text box. With none focused the key is a shortcut:
    /// F (also the same key on an Arabic keyboard) is full-screen video, the rest go to the page.
    func type(_ text: String) {
        DisplayCoordinator.shared.poke()
        if let home {
            home.type(text)
            return
        }
        let web = current
        let isF = ["f", "F", "ب"].contains(text)
        input("type", [text, !isF], in: web) { [weak self] answer in
            guard let self else { return }
            if answer == "free" {
                if isF { self.videoFill.toggle() }
                return
            }
            guard answer == "frame" else { return }
            // The focus is inside another site's frame; only that frame answers "typed".
            let inner = self.frames[ObjectIdentifier(web)] ?? []
            var waiting = inner.count
            var typed = false
            for frame in inner {
                self.input("type", [text, false], in: web, frame: frame) { answer in
                    typed = typed || answer == "typed"
                    waiting -= 1
                    if waiting == 0, !typed, isF { self.videoFill.toggle() }
                }
            }
        }
    }
    func backspace() {
        if let home { home.backspace() } else { toFocusedFrame("backspace") }
    }

    func enter() {
        if let home { home.enter() } else { toFocusedFrame("enter") }
    }

    func zoomBy(_ step: Double) {
        zoom = min(max(((zoom + step) * 20).rounded() / 20, 0.4), 3)
    }
}

extension BrowserModel: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = wantsDesktop ? .desktop : .mobile
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            return (.cancel, preferences)
        }
        if ["http", "https", "about", "blob", "data"].contains(scheme) { return (.allow, preferences) }
        pendingExternalURL = url   // ask before leaving the app
        return (.cancel, preferences)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard navigationAction.targetFrame == nil else { return nil }
        let id = state.newTab(url: navigationAction.request.url)
        let popup = view(for: id, configuration: configuration)
        changed()
        return popup
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        frames[ObjectIdentifier(webView)] = nil
        if webView === views[state.selectedID] {
            videoStatus = VideoStatus()
            GlassesBar.shared.newPage()
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    func webViewDidClose(_ webView: WKWebView) {
        if let id = views.first(where: { $0.value === webView })?.key { close(id) }
    }
}

/// Passes page messages on without the content controller keeping the browser alive.
private final class MessageProxy: NSObject, WKScriptMessageHandler {
    private weak var target: BrowserModel?

    init(_ target: BrowserModel) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated { target?.received(message) }
    }
}
