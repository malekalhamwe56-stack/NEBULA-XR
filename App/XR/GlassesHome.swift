import NebulaCore
import SwiftUI

/// The home screen that is drawn on the glasses. That display takes no touches, so the pointer from the
/// iPhone's trackpad is matched here against the places that can be clicked.
@MainActor
final class GlassesHome: ObservableObject {
    static let shared = GlassesHome()

    enum Page: Equatable {
        case start, cinema, pages
        case series(MediaItem)
    }

    /// 0 shows the left end of the wide canvas and 1 the right end.
    final class Pan: ObservableObject { @Published fileprivate(set) var value = GlassesHome.middle }

    nonisolated static let middle: CGFloat = 0.427

    let map = SpotMap()
    let pan = Pan()

    @Published var page = Page.start { didSet { sheet = 0 } }
    @Published var query = "" { didSet { sheet = 0 } }
    @Published var kind = MediaKind.live {
        didSet {
            category = 0
            sheet = 0
        }
    }
    /// 0 is everything, 1 the favourites, then the provider's categories.
    @Published private(set) var category = 0
    /// Which screenful of a long list is shown.
    @Published private(set) var sheet = 0
    var sheets = 1
    var categoryCount = 2

    /// How much wider the canvas is than the display, in points.
    var extra: CGFloat = 0 { didSet { map.slid = pan.value * extra } }
    private var scrolled: CGFloat = 0

    /// The search box takes the address of a new app instead.
    @Published var adding = false

    /// Still in the middle half of the view, so aiming is easy; the canvas slides near the sides.
    nonisolated static func slide(at x: CGFloat) -> CGFloat {
        if x < 0.25 { return middle * max((x - 0.02) / 0.23, 0) }
        if x > 0.75 { return middle + (1 - middle) * min((x - 0.75) / 0.23, 1) }
        return middle
    }

    /// Returns whether something that can be clicked is under the pointer.
    func move(to point: CGPoint) -> Bool {
        let next = Self.slide(at: point.x)
        if abs(next - pan.value) > 0.0005 {
            pan.value = next
            map.slid = next * extra
        }
        return map.move(to: point)
    }

    func click() { map.click() }

    /// Two fingers turn the page of a long list.
    func scroll(_ dy: CGFloat) {
        scrolled += dy
        guard abs(scrolled) > 160 else { return }
        turn(scrolled > 0 ? 1 : -1)
        scrolled = 0
    }

    func turn(_ step: Int) { sheet = min(max(sheet + step, 0), max(sheets - 1, 0)) }

    func changeCategory(_ step: Int) {
        category = (category + step + categoryCount) % max(categoryCount, 1)
        sheet = 0
    }

    // MARK: Keyboard

    func type(_ text: String) { query += text }
    func backspace() { if !query.isEmpty { query.removeLast() } }

    /// In the cinema the words filter the list; elsewhere they are an address or a web search.
    func enter() {
        BrowserModel.shared.typing = false
        if adding {
            if AppShelf.shared.add(name: "", address: query) { stopAdding() }
            return
        }
        guard page != .cinema, let url = AddressResolver.resolve(query) else { return }
        query = ""
        open(url)
    }

    func search() {
        DisplayCoordinator.shared.showHome = true
        page = .start
        stopAdding()
        BrowserModel.shared.typing = true
    }

    func beginAdding() {
        page = .start
        query = ""
        adding = true
        BrowserModel.shared.typing = true
    }

    private func stopAdding() {
        adding = false
        query = ""
    }

    // MARK: Opening things

    func open(_ url: URL?) {
        if let url { BrowserModel.shared.open(url, inNewTab: true) }
        DisplayCoordinator.shared.showWeb = true
    }

    func openApp(_ app: WebApp) {
        BrowserModel.shared.openApp(app)
        DisplayCoordinator.shared.showWeb = true
    }

    /// Brings the home screen in front, on the given page.
    func show(_ next: Page) {
        page = next
        DisplayCoordinator.shared.showHome = true
    }

    func play(_ item: MediaItem, episode: MediaEpisode? = nil) {
        if item.kind == .series, episode == nil {
            page = .series(item)
            return
        }
        // The iPhone stays a trackpad; the film has its own bar at the top of the glasses.
        Task { await IPTVStore.shared.play(item, episode: episode) }
    }

    func backToVideo() {
        DisplayCoordinator.shared.showWeb = false
        DisplayCoordinator.shared.showHome = false
        DisplayCoordinator.shared.showVideo = true
    }
}
