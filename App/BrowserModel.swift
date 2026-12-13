import NebulaCore
import UIKit
import WebKit

/// Owns the streaming hub's tabs. Web content, including DRM playback, stays inside WebKit;
/// the app never reads video frames from these views.
@MainActor
final class BrowserModel: NSObject, ObservableObject {
    static let shared = BrowserModel()
    private static let liveViewLimit = 4

    @Published private(set) var state: BrowserState
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var isLoading = false
    @Published var pendingExternalURL: URL?
    @Published var desktopSite = false { didSet { current.reload() } }
    @Published var zoom = 1.0 { didSet { DisplayCoordinator.shared.relayout() } }
    @Published var dim = 0.0 { didSet { DisplayCoordinator.shared.relayout() } }
    @Published private(set) var cursor = CGPoint(x: 0.5, y: 0.5)

    private var views: [UUID: WKWebView] = [:]
    private var recentlyUsed: [UUID] = []
    private var observers: [UUID: [NSKeyValueObservation]] = [:]
    private let debouncer = Debouncer()

    private override init() {
        var saved = Storage.load(BrowserState.self, "browser.json") ?? BrowserState()
        saved.repair()
        _state = Published(initialValue: saved)
        super.init()
    }

    // MARK: Web views

    var current: WKWebView { view(for: state.selectedID) }

    /// Creates the tab's web view on demand. Only a few are kept alive to save memory.
    func view(for id: UUID, configuration: WKWebViewConfiguration? = nil) -> WKWebView {
        recentlyUsed.removeAll { $0 == id }
        recentlyUsed.append(id)
        if let existing = views[id] { return existing }

        let web = WKWebView(frame: .zero, configuration: configuration ?? Self.makeConfiguration())
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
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

    private static func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true
        return configuration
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
        views[id]?.stopLoading()
        views[id]?.removeFromSuperview()
        views[id] = nil
        recentlyUsed.removeAll { $0 == id }
    }

    private func sync(_ id: UUID) {
        guard let web = views[id] else { return }
        state.update(tab: id, url: web.url, title: web.title)
        if id == state.selectedID { refreshNavigation() }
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

    func open(_ url: URL, inNewTab: Bool = false) {
        if inNewTab && state.selected.url != nil {
            pauseSelected()
            state.newTab(url: url)
        } else {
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
        if id != state.selectedID && state.layout == .single { pauseSelected() }
        state.select(id)
        changed()
    }

    func close(_ id: UUID) {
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

    private func run(_ script: String) {
        current.evaluateJavaScript(script, completionHandler: nil)
    }

    // These reach a video in the page itself, not one inside a cross-origin frame.
    func playPause() {
        run("(()=>{const v=document.querySelector('video'); if(v){v.paused?v.play():v.pause()}})()")
    }

    func skip(_ seconds: Int) {
        run("(()=>{const v=document.querySelector('video'); if(v){v.currentTime+=\(seconds)}})()")
    }

    func toggleMute() {
        run("(()=>{const v=document.querySelector('video'); if(v){v.muted=!v.muted}})()")
    }

    func moveCursor(dx: CGFloat, dy: CGFloat) {
        cursor = CGPoint(x: min(max(cursor.x + dx, 0), 1), y: min(max(cursor.y + dy, 0), 1))
        DisplayCoordinator.shared.relayout()
    }

    func click() {
        run("(()=>{const e=document.elementFromPoint(\(Double(cursor.x))*window.innerWidth,"
            + "\(Double(cursor.y))*window.innerHeight); if(e){e.focus(); e.click()}})()")
    }

    func scroll(by fraction: CGFloat) {
        let scroller = current.scrollView
        let maximum = max(scroller.contentSize.height - scroller.bounds.height, 0)
        let target = min(max(scroller.contentOffset.y + scroller.bounds.height * fraction, 0), maximum)
        scroller.setContentOffset(CGPoint(x: scroller.contentOffset.x, y: target), animated: true)
    }
}

extension BrowserModel: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.preferredContentMode = desktopSite ? .desktop : .recommended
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

    func webViewDidClose(_ webView: WKWebView) {
        if let id = views.first(where: { $0.value === webView })?.key { close(id) }
    }
}
