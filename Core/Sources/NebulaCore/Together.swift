import Foundation

/// Playback state sent between iPhones watching together.
public struct SyncMessage: Codable, Equatable, Sendable {
    public var title: String
    public var playing: Bool
    public var position: Double

    public init(title: String, playing: Bool, position: Double) {
        self.title = title
        self.playing = playing
        self.position = position
    }

    public func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }

    /// Rejects anything that is not a sensible message from a friend's device.
    public static func decode(_ data: Data) -> SyncMessage? {
        guard data.count < 2_000, let message = try? JSONDecoder().decode(SyncMessage.self, from: data),
              message.position.isFinite, message.position >= 0 else { return nil }
        return message
    }

    /// Where to jump, or nil when close enough that jumping would only stutter.
    public func correction(localPosition: Double) -> Double? {
        abs(localPosition - position) > 1.5 ? position : nil
    }
}

/// Reminds the viewer to rest their eyes after a stretch of continuous watching.
public struct BreakReminder: Sendable {
    public var minutes: Double
    private var watched = 0.0
    private var paused = 0.0

    public init(minutes: Double = 20) { self.minutes = minutes }

    /// Returns true once each time the limit is reached.
    public mutating func tick(playing: Bool, seconds: Double) -> Bool {
        guard seconds > 0, seconds < 5 else { return false }
        if playing {
            paused = 0
            watched += seconds
        } else {
            paused += seconds
            // Half a minute away from the screen counts as a rest.
            if paused >= 30 { watched = 0 }
        }
        guard minutes > 0, watched >= minutes * 60 else { return false }
        watched = 0
        return true
    }
}
