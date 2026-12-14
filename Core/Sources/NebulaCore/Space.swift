import Foundation

/// How the picture is presented: a flat virtual screen, a screen inside a room, or around the viewer.
public enum ViewMode: Int, Codable, CaseIterable, Identifiable, Sendable {
    case flat, theatre, sphere360, sphere180
    public var id: Int { rawValue }
}

public enum RoomKind: Int, Codable, CaseIterable, Identifiable, Sendable {
    case black, cinema, stars, sunset, deepSpace, sea
    public var id: Int { rawValue }
}

public struct SpaceSettings: Codable, Equatable, Sendable {
    public var mode = ViewMode.flat
    public var room = RoomKind.cinema
    public var screenDegrees: Double = 45   // angle the screen spans
    public var curve: Double = 0.2          // 0 flat ... 1 wrapped
    public var lift: Double = 0             // height of the screen centre at distance 1
    public var viewDegrees: Double = 50     // horizontal angle the display covers
    public var followPhone = false

    public init() {}

    public var isValid: Bool {
        (20...130).contains(screenDegrees) && (0...1).contains(curve)
            && (-0.5...0.5).contains(lift) && (30...100).contains(viewDegrees)
    }

    public static let presets: [(id: String, settings: SpaceSettings)] = [
        ("theatre", make(.cinema, 45, 0.15, 0.04)),
        ("imax", make(.cinema, 68, 0.6, 0.06)),
        ("stargazing", make(.stars, 46, 0.3, 0.08)),
        ("sunset", make(.sunset, 42, 0.1, 0.1)),
        ("orbit", make(.deepSpace, 55, 0.7, 0)),
        ("seaside", make(.sea, 44, 0.2, 0.1))
    ]

    private static func make(_ room: RoomKind, _ degrees: Double, _ curve: Double, _ lift: Double) -> SpaceSettings {
        var s = SpaceSettings()
        s.mode = .theatre
        s.room = room
        s.screenDegrees = degrees
        s.curve = curve
        s.lift = lift
        return s
    }
}

/// Where the viewer is looking, from the iPhone's gyroscope or a finger. Radians.
public struct LookTracker: Sendable {
    public private(set) var yaw: Double = 0
    public private(set) var pitch: Double = 0

    public init() {}

    /// `rate` is the gyroscope in device axes and `gravity` the measured down direction.
    /// Turning about the vertical looks around; tipping the top of the phone looks up.
    public mutating func integrate(rate: (x: Double, y: Double, z: Double),
                                   gravity: (x: Double, y: Double, z: Double), seconds: Double) {
        let length = (gravity.x * gravity.x + gravity.y * gravity.y + gravity.z * gravity.z).squareRoot()
        guard length > 0.5, seconds > 0, seconds < 0.5 else { return }
        // A positive rate about "up" turns left, and "up" is minus gravity.
        let turn = (rate.x * gravity.x + rate.y * gravity.y + rate.z * gravity.z) / length
        move(yaw: turn * seconds, pitch: rate.x * seconds)
    }

    /// A drag grabs the scene, so dragging right looks left.
    public mutating func drag(dx: Double, dy: Double) {
        move(yaw: -dx, pitch: dy)
    }

    public mutating func recenter() {
        yaw = 0
        pitch = 0
    }

    private mutating func move(yaw dy: Double, pitch dp: Double) {
        guard dy.isFinite, dp.isFinite else { return }
        yaw = (yaw + dy).remainder(dividingBy: 2 * Double.pi)
        pitch = min(max(pitch + dp, -Double.pi / 2), Double.pi / 2)
    }
}
