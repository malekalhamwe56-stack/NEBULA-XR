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

    /// The renderer's nx_grade (ColorMath.h), on the CPU.
    static func grade(_ input: SIMD3<Float>, _ a: ColorAdjustments) -> SIMD3<Float> {
        func luma(_ v: SIMD3<Float>) -> Float { 0.2126 * v.x + 0.7152 * v.y + 0.0722 * v.z }
        func power(_ v: SIMD3<Float>, _ e: Float) -> SIMD3<Float> {
            SIMD3(pow(max(v.x, 0), e), pow(max(v.y, 0), e), pow(max(v.z, 0), e))
        }
        func bump(_ v: Float, _ centre: Float) -> Float {
            let t = min(abs(v - centre) / 0.25, 1)
            return 1 - t * t * (3 - 2 * t)
        }
        var c = input
        if a.exposure != 0 || a.temperature != 0 || a.tint != 0 {
            let gain = SIMD3<Float>(1 + 0.25 * a.temperature, 1 - 0.2 * a.tint, 1 - 0.25 * a.temperature)
            c = power(power(c, 2.2) * gain * (pow(2, a.exposure) / luma(gain)), 1 / 2.2)
        }
        let y = min(max(luma(c), 0), 1), low = 1 - y
        let tones: Float = 0.12 * a.shadows * bump(y, 0.25) + 0.12 * a.highlights * bump(y, 0.75)
        let ends: Float = 0.08 * a.blacks * low * low * low + 0.08 * a.whites * y * y * y
        c += SIMD3(repeating: tones + ends + 0.25 * a.brightness)
        if a.contrast != 0 { c = (c - 0.5) * (1 + a.contrast) + 0.5 }
        if a.gamma != 1 { c = power(c, 1 / a.gamma) }
        let grey = luma(c)
        let spread = min(max(c.max() - c.min(), 0), 1)
        c = (c - grey) * (a.saturation * (1 + a.vibrance * (1 - spread))) + grey
        if a.hue != 0 {
            let angle = a.hue * .pi / 180
            let cb = c.z - grey, cr = c.x - grey
            let r = grey + cr * cos(angle) - cb * sin(angle)
            let b = grey + cr * sin(angle) + cb * cos(angle)
            c = SIMD3(r, (grey - 0.2126 * r - 0.0722 * b) / 0.7152, b)
        }
        return simd_clamp(c, .zero, .one)
    }

    public static let tableSize = 17

    /// Every colour setting, curve, hue band, wheel and LUT as one table for the browser's GPU pass:
    /// RGB bytes, red changing fastest. Nil when nothing changes the colours.
    public static func table(_ a: ColorAdjustments, grade extra: ColorGrade, lut: CubeLUT?, lutAmount: Float) -> Data? {
        let n = tableSize
        var bytes = Data(capacity: n * n * n * 3)
        var changed = false
        let useLUT = lut != nil && lutAmount > 0, useExtra = !extra.isNeutral
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let source = SIMD3<Float>(Float(r), Float(g), Float(b)) / Float(n - 1)
                    var c = grade(source, a)
                    if useExtra { c = simd_clamp(extra.apply(c), .zero, .one) }
                    if useLUT, let lut { c = simd_clamp(c + (lut.sample(c) - c) * lutAmount, .zero, .one) }
                    if simd_length(c - source) > 0.004 { changed = true }
                    for value in [c.x, c.y, c.z] { bytes.append(UInt8((value * 255).rounded())) }
                }
            }
        }
        return changed ? bytes : nil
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

