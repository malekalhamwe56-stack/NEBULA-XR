import Foundation

public enum SceneKind: String, Codable, CaseIterable, Sendable {
    case dark, bright, people, nature, animation, text, neutral
}

/// Simple measurements of one frame.
public struct SceneStats: Equatable, Sendable {
    public var luminance: Float          // mean 0...1
    public var spread: Float             // standard deviation of luminance
    public var faces: Int
    public var labels: [String]          // image classifier labels, most likely first

    public init(luminance: Float, spread: Float, faces: Int = 0, labels: [String] = []) {
        self.luminance = luminance
        self.spread = spread
        self.faces = faces
        self.labels = labels
    }
}

public enum SceneDirector {
    public static func kind(of stats: SceneStats) -> SceneKind {
        let words = stats.labels.prefix(8).joined(separator: " ")
        func any(_ keys: [String]) -> Bool { keys.contains { words.contains($0) } }
        if any(["cartoon", "anime", "illustration", "drawing"]) { return .animation }
        if stats.luminance < 0.18 { return .dark }
        if stats.faces > 0 { return .people }
        if any(["document", "screenshot", "text"]) { return .text }
        if any(["sky", "mountain", "forest", "plant", "beach", "water", "landscape", "outdoor", "tree", "grass"]) {
            return .nature
        }
        if stats.luminance > 0.62 { return .bright }
        return .neutral
    }

    /// Small changes added on top of the viewer's own settings.
    public static func offsets(for kind: SceneKind, stats: SceneStats) -> [AdjustmentKey: Float] {
        var result: [AdjustmentKey: Float] = [:]
        switch kind {
        case .dark: result = [.shadows: 0.35, .denoise: 0.25, .blacks: -0.1]
        case .bright: result = [.highlights: -0.3, .contrast: 0.05]
        case .people: result = [.faceDetail: 0.4, .vibrance: 0.05]
        case .nature: result = [.vibrance: 0.25, .clarity: 0.2]
        case .animation: result = [.sharpness: 0.25, .deblock: 0.4, .saturation: 0.08]
        case .text: result = [.sharpness: 0.35]
        case .neutral: result = [:]
        }
        // Flat pictures get a little more contrast, whatever the scene.
        if stats.spread < 0.14 { result[.contrast, default: 0] += 0.06 }
        return result
    }

    /// Moves part of the way to the target each step, so changes are not visible jumps.
    public static func blend(_ current: [AdjustmentKey: Float], toward target: [AdjustmentKey: Float],
                             amount: Float) -> [AdjustmentKey: Float] {
        var result: [AdjustmentKey: Float] = [:]
        for key in Set(current.keys).union(target.keys) {
            let from = current[key] ?? 0, to = target[key] ?? 0
            let value = from + (to - from) * min(max(amount, 0), 1)
            if abs(value) > 0.002 { result[key] = value }
        }
        return result
    }

    public static func apply(_ offsets: [AdjustmentKey: Float], to base: ColorAdjustments) -> ColorAdjustments {
        var result = base
        for (key, value) in offsets { result[key] = base[key] + value }
        return result
    }
}

/// Remembers which profile the viewer picks for which kind of scene. Stays on the device.
public struct PresetMemory: Codable, Equatable, Sendable {
    public private(set) var counts: [String: [String: Int]] = [:]

    public init() {}

    public mutating func record(profile: String, scene: SceneKind) {
        counts[scene.rawValue, default: [:]][profile, default: 0] += 1
    }

    /// Suggests only after the same choice has been made a few times.
    public func suggestion(for scene: SceneKind, minimum: Int = 3) -> String? {
        counts[scene.rawValue]?.filter { $0.value >= minimum }
            .max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }
}
