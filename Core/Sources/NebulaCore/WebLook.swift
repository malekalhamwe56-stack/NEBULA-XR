import Foundation
import simd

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

/// One SVG filter primitive, built in the page with DOM calls (some sites forbid HTML strings).
public struct SVGPrimitive: Encodable, Equatable, Sendable {
    public var tag: String
    public var attrs: [String: String]
    public var children: [SVGPrimitive]

    public init(_ tag: String, _ attrs: [String: String], _ children: [SVGPrimitive] = []) {
        self.tag = tag
        self.attrs = attrs
        self.children = children
    }
}

extension WebLook {
    /// Settings the full web filter cannot show at all.
    public static let notInBrowser: [AdjustmentKey] = [.denoise, .deblock, .faceDetail, .grain, .vignette, .halation, .clarity]

    /// The renderer's tone pipeline applied to a grey level, giving one output per channel.
    static func tone(_ x: Float, _ a: ColorAdjustments, _ grade: ColorGrade?) -> SIMD3<Float> {
        func luma(_ v: SIMD3<Float>) -> Float { 0.2126 * v.x + 0.7152 * v.y + 0.0722 * v.z }
        var c = SIMD3<Float>(repeating: x)
        if a.exposure != 0 || a.temperature != 0 || a.tint != 0 {
            let gain = SIMD3<Float>(1 + 0.25 * a.temperature, 1 - 0.2 * a.tint, 1 - 0.25 * a.temperature)
            let linear = SIMD3<Float>(repeating: pow(max(x, 0), 2.2)) * gain * (pow(2, a.exposure) / luma(gain))
            c = SIMD3(pow(max(linear.x, 0), 1 / 2.2), pow(max(linear.y, 0), 1 / 2.2), pow(max(linear.z, 0), 1 / 2.2))
        }
        func bump(_ v: Float, _ centre: Float) -> Float {
            let t = min(max(abs(v - centre) / 0.25, 0), 1)
            return 1 - t * t * (3 - 2 * t)
        }
        let y = min(max(luma(c), 0), 1), low = 1 - y
        let lift = 0.12 * a.shadows * bump(y, 0.25) + 0.12 * a.highlights * bump(y, 0.75)
            + 0.08 * a.blacks * low * low * low + 0.08 * a.whites * y * y * y
        c += SIMD3(repeating: lift + 0.25 * a.brightness)
        if a.contrast != 0 { c = (c - 0.5) * (1 + a.contrast) + 0.5 }
        if a.gamma != 1 {
            let power = 1 / a.gamma
            c = SIMD3(pow(max(c.x, 0), power), pow(max(c.y, 0), power), pow(max(c.z, 0), power))
        }
        c = simd_clamp(c, .zero, .one)
        if let grade, !grade.isNeutral { c = simd_clamp(grade.apply(c), .zero, .one) }
        return c
    }

    /// A fuller SVG version: tone, curves and colour wheels as tables, white balance both ways,
    /// saturation, hue and sharpening. Hue bands, LUTs and texture effects are not included.
    public static func svg(_ a: ColorAdjustments, grade: ColorGrade?) -> [SVGPrimitive] {
        var out: [SVGPrimitive] = []
        let samples = (0...32).map { tone(Float($0) / 32, a, grade) }
        if samples.enumerated().contains(where: { abs($0.element.x - Float($0.offset) / 32) > 0.002
            || abs($0.element.y - Float($0.offset) / 32) > 0.002 || abs($0.element.z - Float($0.offset) / 32) > 0.002 }) {
            func table(_ pick: (SIMD3<Float>) -> Float) -> String {
                samples.map { String(format: "%.4f", pick($0)) }.joined(separator: " ")
            }
            out.append(SVGPrimitive("feComponentTransfer", [:], [
                SVGPrimitive("feFuncR", ["type": "table", "tableValues": table { $0.x }]),
                SVGPrimitive("feFuncG", ["type": "table", "tableValues": table { $0.y }]),
                SVGPrimitive("feFuncB", ["type": "table", "tableValues": table { $0.z }])
            ]))
        }
        let saturation = max(a.saturation * (1 + 0.5 * a.vibrance), 0)
        if abs(saturation - 1) > 0.001 {
            out.append(SVGPrimitive("feColorMatrix", ["type": "saturate", "values": String(format: "%.3f", saturation)]))
        }
        if abs(a.hue) > 0.01 {
            out.append(SVGPrimitive("feColorMatrix", ["type": "hueRotate", "values": String(format: "%.2f", a.hue)]))
        }
        if a.sharpness > 0.001 {
            let k = a.sharpness * 0.5
            let kernel = [0, -k, 0, -k, 1 + 4 * k, -k, 0, -k, 0].map { String(format: "%.3f", $0) }.joined(separator: " ")
            out.append(SVGPrimitive("feConvolveMatrix", ["order": "3", "kernelMatrix": kernel,
                                                         "preserveAlpha": "true", "edgeMode": "duplicate"]))
        }
        return out
    }
}
