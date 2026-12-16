import Foundation

/// The picture settings as a CSS filter for videos in web pages. CSS can only express part of
/// what the Metal renderer does: exposure, brightness, contrast, saturation, vibrance, hue and warmth.
public enum WebLook {
    public static func filter(_ a: ColorAdjustments) -> String {
        var parts: [String] = []
        func add(_ name: String, _ value: Float, neutral: Float, unit: String = "") {
            guard abs(value - neutral) > 0.001 else { return }
            parts.append(String(format: "%@(%.3f%@)", name, value, unit))
        }
        add("brightness", pow(2, a.exposure) * (1 + 0.5 * a.brightness), neutral: 1)
        add("contrast", max(1 + a.contrast, 0), neutral: 1)
        add("saturate", max(a.saturation * (1 + 0.5 * a.vibrance), 0), neutral: 1)
        add("hue-rotate", a.hue, neutral: 0, unit: "deg")
        // Warmer only: CSS has no cooling filter that leaves other colours alone.
        add("sepia", max(a.temperature, 0) * 0.3, neutral: 0)
        return parts.joined(separator: " ")
    }

    /// True when the browser shows a setting the way the renderer would only approximately or not at all.
    public static func unsupported(_ a: ColorAdjustments) -> [AdjustmentKey] {
        let shown: Set<AdjustmentKey> = [.exposure, .brightness, .contrast, .saturation, .vibrance, .hue]
        return AdjustmentKey.allCases.filter { key in
            guard a[key] != key.neutral, !shown.contains(key) else { return false }
            return !(key == .temperature && a.temperature > 0)
        }
    }
}
