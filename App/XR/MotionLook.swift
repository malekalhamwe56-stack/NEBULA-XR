import CoreMotion
import NebulaCore

/// The direction used by the theatre and 360 views, from the iPhone's gyroscope or a drag.
/// The glasses' own head tracking is not offered to iOS apps.
@MainActor
final class MotionLook {
    static let shared = MotionLook()

    private(set) var look = LookTracker()
    private let manager = CMMotionManager()
    private var last: TimeInterval?

    var available: Bool { manager.isDeviceMotionAvailable }

    func setFollowing(_ on: Bool) {
        guard on != manager.isDeviceMotionActive else { return }
        if on, manager.isDeviceMotionAvailable {
            last = nil
            manager.deviceMotionUpdateInterval = 1.0 / 60
            manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let motion else { return }
                let rate = motion.rotationRate, down = motion.gravity, time = motion.timestamp
                MainActor.assumeIsolated {
                    self?.integrate((rate.x, rate.y, rate.z), (down.x, down.y, down.z), time)
                }
            }
        } else {
            manager.stopDeviceMotionUpdates()
        }
    }

    private func integrate(_ rate: (Double, Double, Double), _ gravity: (Double, Double, Double), _ time: TimeInterval) {
        if let last {
            look.integrate(rate: rate, gravity: gravity, seconds: time - last)
        }
        last = time
    }

    func drag(dx: Double, dy: Double) { look.drag(dx: dx, dy: dy) }

    func recenter() { look.recenter() }
}
