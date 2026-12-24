import CoreMotion
import Foundation
import simd

/// Where the middle of the lens lies on the picture. While the glasses hold the picture still in the room,
/// it moves over the picture as the head turns, and the colour correction has to move with it: the lens shows
/// no fringes in its own middle. VITURE has no way for iPhone apps to read the head, so AirPods can do it.
@MainActor
final class LensCentre: NSObject, ObservableObject {
    static let shared = LensCentre()

    enum Mode: String, CaseIterable {
        case fixed, pointer, head
    }

    enum Status {
        case off, notPossible, refused, waiting, working
    }

    @Published var mode: Mode {
        didSet {
            guard mode != oldValue else { return }
            UserDefaults.standard.set(mode.rawValue, forKey: "lensCentreMode")
            restart()
        }
    }
    @Published private(set) var status = Status.off
    /// From the middle of the picture, in half screen widths, y downwards.
    private(set) var offset = SIMD2<Float>(0, 0)

    private let headphones = CMHeadphoneMotionManager()
    private var start: simd_quatd?
    private var latest: simd_quatd?
    /// Screen halves for each unit of the head's turn. Its sign also settles which way counts as right.
    private var reach: Float
    private var target = SIMD2<Float>(0, 0)
    private var easing: Task<Void, Never>?
    private var resting: Task<Void, Never>?

    private override init() {
        mode = Mode(rawValue: UserDefaults.standard.string(forKey: "lensCentreMode") ?? "") ?? .fixed
        let saved = UserDefaults.standard.float(forKey: "lensCentreReach")
        reach = saved == 0 ? 1 / Float(tan(25.0 * .pi / 180)) : saved   // about half of the glasses' width
        super.init()
        headphones.delegate = self
        restart()
    }

    private func restart() {
        headphones.stopDeviceMotionUpdates()
        start = nil
        latest = nil
        move(to: SIMD2(0, 0))
        status = .off
        guard mode == .head else { return }
        guard headphones.isDeviceMotionAvailable else {
            status = .notPossible
            return
        }
        switch CMHeadphoneMotionManager.authorizationStatus() {
        case .denied, .restricted:
            status = .refused
            return
        default: status = .waiting
        }
        headphones.startDeviceMotionUpdates(to: .main) { motion, error in
            let q = motion?.attitude.quaternion
            let failed = error != nil
            MainActor.assumeIsolated {
                let me = LensCentre.shared
                guard me.mode == .head else { return }
                if let q {
                    me.turned(simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w))
                } else if failed {
                    let answer = CMHeadphoneMotionManager.authorizationStatus()
                    me.status = answer == .denied || answer == .restricted ? .refused : .waiting
                }
            }
        }
    }

    // MARK: Head

    /// How far the nose has turned from the start: to the side, and down.
    private var turn: SIMD2<Float>? {
        guard let start, let latest else { return nil }
        let nose = (start.inverse * latest).act(SIMD3(0, 1, 0))
        let ahead = max(nose.y, 0.2)
        return SIMD2(Float(nose.x / ahead), Float(-nose.z / ahead))
    }

    private func turned(_ now: simd_quatd) {
        latest = now
        if start == nil { start = now }
        if status != .working { status = .working }
        guard let turn else { return }
        // A little calmer than the raw readings.
        move(to: offset + (turn * reach - offset) * 0.5)
    }

    /// The head looks at the middle of the picture now.
    func centreHere() {
        start = latest
        move(to: SIMD2(0, 0))
    }

    /// The head looks at the right edge of the picture now. Returns false when it has hardly turned.
    func rightEdgeHere() -> Bool {
        guard let turn, abs(turn.x) > 0.12 else { return false }
        reach = 1 / turn.x
        UserDefaults.standard.set(reach, forKey: "lensCentreReach")
        return true
    }

    // MARK: Pointer

    /// The pointer stands for the place looked at, until it is left alone.
    func pointer(at point: SIMD2<Float>) {
        guard mode == .pointer else { return }
        head(for: point)
        resting?.cancel()
        resting = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled, let self, self.mode == .pointer { self.head(for: SIMD2(0, 0)) }
        }
    }

    private func head(for point: SIMD2<Float>) {
        target = point
        guard easing == nil else { return }
        easing = Task { @MainActor [weak self] in
            while let self, self.mode == .pointer {
                let way = self.target - self.offset
                if simd_length(way) < 0.004 { break }
                self.move(to: self.offset + way * 0.3)
                try? await Task.sleep(for: .milliseconds(33))
            }
            self?.easing = nil
        }
    }

    private func move(to next: SIMD2<Float>) {
        let inside = simd_clamp(next, SIMD2(-1.6, -1.6), SIMD2(1.6, 1.6))
        guard simd_length(inside - offset) > 0.002 || (inside == .zero && offset != .zero) else { return }
        offset = inside
        DisplayCoordinator.shared.lensMoved()
    }
}

extension LensCentre: CMHeadphoneMotionManagerDelegate {
    nonisolated func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {}

    nonisolated func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        Task { @MainActor in
            let me = LensCentre.shared
            guard me.mode == .head else { return }
            me.start = nil
            me.latest = nil
            me.status = .waiting
            me.move(to: SIMD2(0, 0))
        }
    }
}
