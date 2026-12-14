import Foundation

/// Curves, per-hue HSL, lift/gamma/gain and an imported LUT. Baked into one 3D table for the GPU.
public struct ColorGrade: Codable, Equatable, Sendable {
    public enum Channel: Int, CaseIterable, Identifiable, Sendable {
        case master, red, green, blue
        public var id: Int { rawValue }
    }

    public enum HueBand: Int, CaseIterable, Identifiable, Sendable {
        case red, orange, yellow, green, aqua, blue, purple, magenta
        public var id: Int { rawValue }
        public var centre: Float { [0, 30, 60, 120, 180, 240, 275, 315][rawValue] }
    }

    public enum Wheel: Int, CaseIterable, Identifiable, Sendable {
        case lift, gamma, gain
        public var id: Int { rawValue }
    }

    public struct Band: Codable, Equatable, Sendable {
        public var hue: Float = 0          // degrees, -30...30
        public var saturation: Float = 0   // -1...1
        public var luminance: Float = 0    // -1...1
        public init() {}
    }

    public static let inputs: [Float] = [0, 0.25, 0.5, 0.75, 1]

    /// Output level at each of `inputs`, per channel.
    public var curves: [[Float]] = Array(repeating: ColorGrade.inputs, count: 4)
    public var bands: [Band] = Array(repeating: Band(), count: 8)
    /// Red, green and blue amounts (-1...1) for lift, gamma and gain.
    public var wheels: [[Float]] = Array(repeating: [0, 0, 0], count: 3)

    public init() {}

    public var isNeutral: Bool { self == ColorGrade() }

    /// A damaged or hand-edited file must not crash the renderer.
    public var isValid: Bool {
        curves.count == 4 && curves.allSatisfy { $0.count == 5 && $0.allSatisfy(\.isFinite) }
            && bands.count == 8 && wheels.count == 3
            && wheels.allSatisfy { $0.count == 3 && $0.allSatisfy(\.isFinite) }
    }

    /// Monotone cubic interpolation, so a rising curve never overshoots.
    public static func curve(_ x: Float, _ y: [Float]) -> Float {
        let n = inputs.count
        guard y.count == n else { return x }
        var slope = [Float](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) { slope[i] = (y[i + 1] - y[i]) / (inputs[i + 1] - inputs[i]) }
        var tangent = [Float](repeating: 0, count: n)
        tangent[0] = slope[0]
        tangent[n - 1] = slope[n - 2]
        for i in 1..<(n - 1) {
            tangent[i] = slope[i - 1] * slope[i] <= 0 ? 0 : 2 / (1 / slope[i - 1] + 1 / slope[i])
        }
        let value = min(max(x, 0), 1)
        var i = 0
        while i < n - 2 && value > inputs[i + 1] { i += 1 }
        let h = inputs[i + 1] - inputs[i]
        let t = (value - inputs[i]) / h
        let t2 = t * t, t3 = t2 * t
        let a = (2 * t3 - 3 * t2 + 1) * y[i]
        let b = (t3 - 2 * t2 + t) * h * tangent[i]
        let c = (3 * t2 - 2 * t3) * y[i + 1]
        let d = (t3 - t2) * h * tangent[i + 1]
        return min(max(a + b + c + d, 0), 1)
    }

    static func hsl(_ c: SIMD3<Float>) -> (h: Float, s: Float, l: Float) {
        let high = max(c.x, c.y, c.z), low = min(c.x, c.y, c.z)
        let l = (high + low) / 2, d = high - low
        guard d > 1e-5 else { return (0, 0, l) }
        let s = d / (1 - abs(2 * l - 1))
        var h: Float
        if high == c.x { h = (c.y - c.z) / d } else if high == c.y { h = (c.z - c.x) / d + 2 } else { h = (c.x - c.y) / d + 4 }
        h *= 60
        if h < 0 { h += 360 }
        return (h, min(s, 1), l)
    }

    static func rgb(h: Float, s: Float, l: Float) -> SIMD3<Float> {
        let c = (1 - abs(2 * l - 1)) * s
        var hue = h.truncatingRemainder(dividingBy: 360)
        if hue < 0 { hue += 360 }
        let p = hue / 60
        let x = c * (1 - abs(p.truncatingRemainder(dividingBy: 2) - 1))
        let base: SIMD3<Float>
        switch Int(p) {
        case 0: base = SIMD3(c, x, 0)
        case 1: base = SIMD3(x, c, 0)
        case 2: base = SIMD3(0, c, x)
        case 3: base = SIMD3(0, x, c)
        case 4: base = SIMD3(x, 0, c)
        default: base = SIMD3(c, 0, x)
        }
        return base + SIMD3(repeating: l - c / 2)
    }

    /// The two bands around a hue and how much each one applies.
    static func weights(hue: Float) -> [(Int, Float)] {
        let centres = HueBand.allCases.map(\.centre)
        for i in 0..<centres.count {
            let start = centres[i]
            let end = i + 1 < centres.count ? centres[i + 1] : 360
            if hue >= start && hue <= end {
                let t = (hue - start) / (end - start)
                return [(i, 1 - t), ((i + 1) % centres.count, t)]
            }
        }
        return [(0, 1)]
    }

    public func apply(_ input: SIMD3<Float>) -> SIMD3<Float> {
        var c = input
        for i in 0..<3 {
            var v = c[i]
            v += wheels[0][i] * 0.25 * (1 - v)                       // lift: mostly shadows
            v *= 1 + wheels[2][i] * 0.5                              // gain: mostly highlights
            v = pow(min(max(v, 0), 1), 1 / (1 + wheels[1][i] * 0.5)) // gamma: mid-tones
            v = Self.curve(v, curves[0])
            c[i] = Self.curve(v, curves[i + 1])
        }
        if bands.contains(where: { $0 != Band() }) {
            var (h, s, l) = Self.hsl(c)
            if s > 0 {
                var shift: Float = 0, saturation: Float = 0, luminance: Float = 0
                for (index, weight) in Self.weights(hue: h) {
                    shift += bands[index].hue * weight
                    saturation += bands[index].saturation * weight
                    luminance += bands[index].luminance * weight
                }
                h += shift
                l = min(max(l + luminance * 0.25 * s, 0), 1)
                s = min(max(s * (1 + saturation), 0), 1)
                c = Self.rgb(h: h, s: s, l: l)
            }
        }
        return c
    }

    /// Table indexed [blue][green][red], the layout of a Metal 3D texture.
    public func bake(size: Int = 33, lut: CubeLUT? = nil, lutAmount: Float = 1) -> [SIMD4<Float>] {
        var table = [SIMD4<Float>]()
        table.reserveCapacity(size * size * size)
        let step = 1 / Float(size - 1)
        let neutral = isNeutral || !isValid
        for b in 0..<size {
            for g in 0..<size {
                for r in 0..<size {
                    var c = SIMD3(Float(r), Float(g), Float(b)) * step
                    if !neutral { c = apply(c) }
                    if let lut {
                        c += (lut.sample(c) - c) * min(max(lutAmount, 0), 1)
                    }
                    let clipped = c.clamped(lowerBound: SIMD3(repeating: 0), upperBound: SIMD3(repeating: 1))
                    table.append(SIMD4(clipped.x, clipped.y, clipped.z, 1))
                }
            }
        }
        return table
    }
}

/// A 3D LUT in the common .cube text format.
public struct CubeLUT: Equatable, Sendable {
    public enum ParseError: Error, Equatable { case tooLarge, noSize, wrongCount, badLine }

    public let size: Int
    public let values: [SIMD3<Float>]   // red changes fastest

    public static func parse(_ text: String) throws -> CubeLUT {
        guard text.utf8.count <= 8_000_000 else { throw ParseError.tooLarge }
        var size = 0
        var values: [SIMD3<Float>] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("TITLE") || line.hasPrefix("DOMAIN_") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.first == "LUT_3D_SIZE" {
                guard parts.count == 2, let n = Int(parts[1]), (2...65).contains(n) else { throw ParseError.noSize }
                size = n
                continue
            }
            if parts.first == "LUT_1D_SIZE" { throw ParseError.noSize }
            guard parts.count == 3, let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]),
                  r.isFinite, g.isFinite, b.isFinite else { throw ParseError.badLine }
            values.append(SIMD3(r, g, b))
            if values.count > 65 * 65 * 65 { throw ParseError.tooLarge }
        }
        guard size > 0 else { throw ParseError.noSize }
        guard values.count == size * size * size else { throw ParseError.wrongCount }
        return CubeLUT(size: size, values: values)
    }

    public func sample(_ c: SIMD3<Float>) -> SIMD3<Float> {
        let top = Float(size - 1)
        let p = c.clamped(lowerBound: SIMD3(repeating: 0), upperBound: SIMD3(repeating: 1)) * top
        let r0 = Int(p.x), g0 = Int(p.y), b0 = Int(p.z)
        let r1 = min(r0 + 1, size - 1), g1 = min(g0 + 1, size - 1), b1 = min(b0 + 1, size - 1)
        let t = p - SIMD3(Float(r0), Float(g0), Float(b0))
        func at(_ r: Int, _ g: Int, _ b: Int) -> SIMD3<Float> { values[r + size * (g + size * b)] }
        func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
        let low = mix(mix(at(r0, g0, b0), at(r1, g0, b0), t.x), mix(at(r0, g1, b0), at(r1, g1, b0), t.x), t.y)
        let high = mix(mix(at(r0, g0, b1), at(r1, g0, b1), t.x), mix(at(r0, g1, b1), at(r1, g1, b1), t.x), t.y)
        return mix(low, high, t.z)
    }
}
