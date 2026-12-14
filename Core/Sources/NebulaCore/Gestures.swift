import Foundation

/// One hand seen by the camera, in image coordinates 0...1. Fingers are index, middle, ring, little.
public struct HandPose: Sendable {
    public var wristX, wristY: Double
    public var tips: [(x: Double, y: Double)]
    public var joints: [(x: Double, y: Double)]

    public init(wrist: (x: Double, y: Double), tips: [(x: Double, y: Double)], joints: [(x: Double, y: Double)]) {
        wristX = wrist.x
        wristY = wrist.y
        self.tips = tips
        self.joints = joints
    }

    /// All four fingers stretched: each tip clearly farther from the wrist than its middle joint.
    public var isOpen: Bool {
        guard tips.count == 4, joints.count == 4 else { return false }
        return zip(tips, joints).allSatisfy { tip, joint in
            hypot(tip.x - wristX, tip.y - wristY) > 1.25 * hypot(joint.x - wristX, joint.y - wristY)
        }
    }
}

public enum HandGesture: Equatable, Sendable {
    case playPause, forward, back
}

/// An open palm held still pauses or plays; an open palm swept sideways skips.
public struct HandGestureRecognizer: Sendable {
    private var track: [(time: Double, x: Double, y: Double)] = []
    private var heldSince: Double?
    private var fired = false
    private var quietUntil = 0.0

    public init() {}

    /// `x` grows to the right of the camera image, which is the viewer's left.
    public mutating func update(_ pose: HandPose?, time: Double) -> HandGesture? {
        guard let pose, pose.isOpen else {
            // Closing or removing the hand arms the next gesture.
            track = []
            heldSince = nil
            fired = false
            return nil
        }
        track.append((time, pose.wristX, pose.wristY))
        track.removeAll { time - $0.time > 0.5 }
        guard time >= quietUntil, !fired, let first = track.first else { return nil }

        let moved = pose.wristX - first.x
        if abs(moved) > 0.22 {
            fired = true
            quietUntil = time + 1
            return moved < 0 ? .forward : .back
        }
        let still = track.allSatisfy { hypot($0.x - pose.wristX, $0.y - pose.wristY) < 0.05 }
        if !still {
            heldSince = nil
            return nil
        }
        let since = heldSince ?? time
        heldSince = since
        if time - since >= 0.8 {
            fired = true
            quietUntil = time + 1
            return .playPause
        }
        return nil
    }
}
