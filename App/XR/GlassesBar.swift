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

/// The control bar at the top of the glasses. It comes when the pointer is pushed against the top edge and
/// goes when the pointer leaves. It offers only what suits the thing on screen.
@MainActor
final class GlassesBar: ObservableObject {
    static let shared = GlassesBar()

    enum Video: String { case none, playing, paused }

    let map = SpotMap()
    @Published private(set) var visible = false
    /// The page's main video, asked from the page while the bar is up. Small adverts do not count.
    @Published private(set) var video = Video.none
    @Published private(set) var speed = 1.0

    /// The bar's part of the screen's height, counted from the top.
    private static let reach: CGFloat = 0.15
    private var hiding: Task<Void, Never>?
    private var asking: Task<Void, Never>?

    /// Returns true while the pointer is on the bar, so that the page underneath gets nothing.
    func move(to point: CGPoint) -> Bool {
        if !visible, point.y < 0.012 { show() }
        guard visible else { return false }
        if point.y < Self.reach {
            hiding?.cancel()
            hiding = nil
            map.move(to: point)
            return true
        }
        map.leave()
        if hiding == nil {
            hiding = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { self?.hide() }
            }
        }
        return false
    }

    var isOverBar: Bool { visible && BrowserModel.shared.cursor.y < Self.reach }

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
        hiding?.cancel()
        hiding = nil
        asking?.cancel()
        asking = nil
        map.leave()
        if visible { visible = false }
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
