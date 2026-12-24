import NebulaCore
import SwiftUI

/// The places on one glasses surface that the pointer can click.
@MainActor
final class SpotMap {
    /// Kept apart from the rest, so moving the pointer does not redraw every panel.
    final class Hover: ObservableObject { @Published fileprivate(set) var spot: UUID? }

    let hover = Hover()
    var size = CGSize.zero
    /// How far the surface under the fixed parts has slid, in points.
    var slid: CGFloat = 0

    private struct Spot {
        var frame: CGRect
        var fixed: Bool
        var action: (CGFloat) -> Void
    }
    private var spots: [UUID: Spot] = [:]
    private var pointer = CGPoint(x: 0.5, y: 0.5)

    func place(_ id: UUID, frame: CGRect, fixed: Bool, action: @escaping (CGFloat) -> Void) {
        spots[id] = Spot(frame: frame, fixed: fixed, action: action)
    }

    func remove(_ id: UUID) {
        spots[id] = nil
        if hover.spot == id { hover.spot = nil }
    }

    private func hit() -> (id: UUID, along: CGFloat)? {
        let seen = CGPoint(x: pointer.x * size.width, y: pointer.y * size.height)
        // The fixed parts lie over the rest, so they are asked first.
        for fixed in [true, false] {
            let point = fixed ? seen : CGPoint(x: seen.x + slid, y: seen.y)
            let found = spots.filter { $0.value.fixed == fixed && $0.value.frame.contains(point) }
                .min { $0.value.frame.width * $0.value.frame.height < $1.value.frame.width * $1.value.frame.height }
            if let found, found.value.frame.width > 0 {
                return (found.key, (point.x - found.value.frame.minX) / found.value.frame.width)
            }
        }
        return nil
    }

    /// Returns whether something that can be clicked is under the pointer.
    @discardableResult
    func move(to point: CGPoint) -> Bool {
        pointer = point
        let found = hit()?.id
        if found != hover.spot { hover.spot = found }
        return found != nil
    }

    func leave() {
        if hover.spot != nil { hover.spot = nil }
    }

    func click() {
        guard let found = hit() else { return }
        spots[found.id]?.action(min(max(found.along, 0), 1))
    }
}

/// The bars over pages and films. The controls come when the pointer is pushed against the top edge; they
/// offer only what suits the thing on screen. The dock comes from the bottom edge, only where the dock itself is.
/// Both go when the pointer leaves.
@MainActor
final class GlassesBar: ObservableObject {
    static let shared = GlassesBar()

    enum Video: String { case none, playing, paused }

    /// Short words in the middle of the glasses.
    enum Message { case turnOn3D, turnOff3D, no3D, pressAgain }
    @Published private(set) var message: Message?
    private var telling: Task<Void, Never>?

    func say(_ next: Message) {
        message = next
        telling?.cancel()
        telling = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { self?.message = nil }
        }
    }

    let map = SpotMap()
    /// The bar's own width as part of the screen's, measured when it was last drawn.
    var width: CGFloat = 0.5
    @Published private(set) var visible = false
    @Published private(set) var dockVisible = false
    /// The page's main video, asked from the page while the bar is up. Small adverts do not count.
    @Published private(set) var video = Video.none
    @Published private(set) var speed = 1.0

    /// The bar's part of the screen's height, counted from the top.
    private var reach: CGFloat {
        DisplayCoordinator.shared.content == .web && !BrowserModel.shared.videoFill ? 0.24 : 0.15
    }

    private func overControls(_ point: CGPoint, slack: CGFloat) -> Bool {
        abs(point.x - 0.5) < width / 2 + slack
    }
    private var hiding: Task<Void, Never>?
    private var dockHiding: Task<Void, Never>?
    private var asking: Task<Void, Never>?

    /// The dock's part of the screen: its width follows the number of icons.
    private func overDock(_ point: CGPoint, slack: CGFloat) -> Bool {
        let width = HomeDock.width(recent: AppShelf.shared.recent.count) / 1920 + slack * 2
        return abs(point.x - 0.5) < width / 2
    }

    private func onTop(_ point: CGPoint) -> Bool { visible && point.y < reach && overControls(point, slack: 0.02) }
    private func onDock(_ point: CGPoint) -> Bool { dockVisible && point.y > 0.86 && overDock(point, slack: 0.02) }

    /// Returns true while the pointer is on a bar, so that the page underneath gets nothing.
    func move(to point: CGPoint) -> Bool {
        if !visible, point.y < 0.012, overControls(point, slack: 0) { show() }
        if !dockVisible, point.y > 0.985, overDock(point, slack: 0) { dockVisible = true }
        guard visible || dockVisible else { return false }
        let top = onTop(point), bottom = onDock(point)
        if top {
            hiding?.cancel()
            hiding = nil
        } else if visible, hiding == nil {
            hiding = later { $0.hideControls() }
        }
        if bottom {
            dockHiding?.cancel()
            dockHiding = nil
        } else if dockVisible, dockHiding == nil {
            dockHiding = later { $0.hideDock() }
        }
        if top || bottom { map.move(to: point) } else { map.leave() }
        return top || bottom
    }

    private func later(_ work: @escaping @MainActor (GlassesBar) -> Void) -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled, let self { work(self) }
        }
    }

    var isOverBar: Bool {
        let point = DisplayCoordinator.shared.aim(BrowserModel.shared.cursor)
        return onTop(point) || onDock(point)
    }

    private func show() {
        visible = true
        asking?.cancel()
        asking = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.ask()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func hide() {
        hideControls()
        hideDock()
    }

    private func hideControls() {
        hiding?.cancel()
        hiding = nil
        asking?.cancel()
        asking = nil
        map.leave()
        if visible { visible = false }
    }

    func hideDock() {
        dockHiding?.cancel()
        dockHiding = nil
        map.leave()
        if dockVisible { dockVisible = false }
    }

    private func ask() {
        guard DisplayCoordinator.shared.content == .web else { return }
        BrowserModel.shared.mainVideo { [weak self] answer in
            let next = Video(rawValue: answer) ?? .none
            if self?.video != next { self?.video = next }
        }
    }

    /// Asks again shortly after a button was used, so its symbol follows.
    func soon() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            self?.ask()
        }
    }

    func nextSpeed() {
        let speeds = [1, 1.25, 1.5, 2, 0.75]
        speed = speeds[((speeds.firstIndex(of: speed) ?? 0) + 1) % speeds.count]
        BrowserModel.shared.setSpeed(speed)
    }

    func newPage() {
        video = .none
        speed = 1
    }
}
