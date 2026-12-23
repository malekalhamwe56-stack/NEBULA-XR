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

    /// Kept apart from the rest, so moving the pointer does not redraw every panel.
    final class Hover: ObservableObject { @Published fileprivate(set) var spot: UUID? }
    /// 0 shows the left end of the wide canvas and 1 the right end.
    final class Pan: ObservableObject { @Published fileprivate(set) var value = GlassesHome.middle }

    nonisolated static let middle: CGFloat = 0.427

    let hover = Hover()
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

    /// The visible size, and how much wider the canvas is, in points.
    var size = CGSize.zero
    var extra: CGFloat = 0

    private struct Spot {
        var frame: CGRect
        var fixed: Bool
        var action: (CGFloat) -> Void
    }
    private var spots: [UUID: Spot] = [:]
    private var pointer = CGPoint(x: 0.5, y: 0.5)
    private var scrolled: CGFloat = 0

    func place(_ id: UUID, frame: CGRect, fixed: Bool, action: @escaping (CGFloat) -> Void) {
        spots[id] = Spot(frame: frame, fixed: fixed, action: action)
    }

    func remove(_ id: UUID) {
        spots[id] = nil
        if hover.spot == id { hover.spot = nil }
    }

    private func hit() -> (id: UUID, along: CGFloat)? {
        let seen = CGPoint(x: pointer.x * size.width, y: pointer.y * size.height)
        let inside = CGPoint(x: seen.x + pan.value * extra, y: seen.y)
        // The dock lies over the canvas, so it is asked first.
        for fixed in [true, false] {
            let point = fixed ? seen : inside
            let found = spots.filter { $0.value.fixed == fixed && $0.value.frame.contains(point) }
                .min { $0.value.frame.width * $0.value.frame.height < $1.value.frame.width * $1.value.frame.height }
            if let found, found.value.frame.width > 0 {
                return (found.key, (point.x - found.value.frame.minX) / found.value.frame.width)
            }
        }
        return nil
    }

    /// Still in the middle half of the view, so aiming is easy; the canvas slides near the sides.
    nonisolated static func slide(at x: CGFloat) -> CGFloat {
        if x < 0.25 { return middle * max((x - 0.02) / 0.23, 0) }
        if x > 0.75 { return middle + (1 - middle) * min((x - 0.75) / 0.23, 1) }
        return middle
    }

    /// Returns whether something that can be clicked is under the pointer.
    func move(to point: CGPoint) -> Bool {
        pointer = point
        let next = Self.slide(at: point.x)
        if abs(next - pan.value) > 0.0005 { pan.value = next }
        let found = hit()?.id
        if found != hover.spot { hover.spot = found }
        return found != nil
    }

    func click() {
        guard let found = hit() else { return }
        spots[found.id]?.action(min(max(found.along, 0), 1))
    }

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
        guard page != .cinema, let url = AddressResolver.resolve(query) else { return }
        query = ""
        open(url)
    }

    // MARK: Opening things

    func open(_ url: URL?) {
        if let url { BrowserModel.shared.open(url, inNewTab: true) }
        DisplayCoordinator.shared.showWeb = true
    }

    func play(_ item: MediaItem, episode: MediaEpisode? = nil) {
        if item.kind == .series, episode == nil {
            page = .series(item)
            return
        }
        AppModel.shared.tab = .cinema   // the iPhone shows the player's controls
        Task { await IPTVStore.shared.play(item, episode: episode) }
    }

    func backToVideo() {
        DisplayCoordinator.shared.showWeb = false
        DisplayCoordinator.shared.showHome = false
        DisplayCoordinator.shared.showVideo = true
    }
}
