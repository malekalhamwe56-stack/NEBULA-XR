import Foundation

public enum AdjustmentKey: String, CaseIterable, Identifiable, Sendable {
    case exposure, brightness, contrast, saturation, vibrance, temperature, tint
    case highlights, shadows, whites, blacks, gamma, hue, sharpness, denoise
    case clarity, deblock, faceDetail, grain, vignette, halation

    public var id: String { rawValue }

    public var range: ClosedRange<Float> {
        switch self {
        case .exposure: return -2...2
        case .contrast: return -0.5...0.5
        case .saturation: return 0...2
        case .gamma: return 0.5...2
        case .hue: return -180...180
        case .sharpness, .denoise, .deblock, .faceDetail, .grain, .vignette, .halation: return 0...1
        default: return -1...1
        }
    }

    public var neutral: Float {
        switch self {
        case .saturation, .gamma: return 1
        default: return 0
        }
    }
}

/// Non-destructive picture settings. Neutral values leave the picture untouched.
public struct ColorAdjustments: Codable, Equatable, Sendable {
    public private(set) var exposure: Float = 0
    public private(set) var brightness: Float = 0
    public private(set) var contrast: Float = 0
    public private(set) var saturation: Float = 1
    public private(set) var vibrance: Float = 0
    public private(set) var temperature: Float = 0
    public private(set) var tint: Float = 0
    public private(set) var highlights: Float = 0
    public private(set) var shadows: Float = 0
    public private(set) var whites: Float = 0
    public private(set) var blacks: Float = 0
    public private(set) var gamma: Float = 1
    public private(set) var hue: Float = 0
    public private(set) var sharpness: Float = 0
    public private(set) var denoise: Float = 0
    public private(set) var clarity: Float = 0
    public private(set) var deblock: Float = 0
    public private(set) var faceDetail: Float = 0
    public private(set) var grain: Float = 0
    public private(set) var vignette: Float = 0
    public private(set) var halation: Float = 0

    public init() {}

    public init(_ values: [AdjustmentKey: Float]) {
        for (key, value) in values { self[key] = value }
    }

    /// Reading and writing go through here, so values are always inside their range.
    public subscript(key: AdjustmentKey) -> Float {
        get {
            switch key {
            case .exposure: return exposure
            case .brightness: return brightness
            case .contrast: return contrast
            case .saturation: return saturation
            case .vibrance: return vibrance
            case .temperature: return temperature
            case .tint: return tint
            case .highlights: return highlights
            case .shadows: return shadows
            case .whites: return whites
            case .blacks: return blacks
            case .gamma: return gamma
            case .hue: return hue
            case .sharpness: return sharpness
            case .denoise: return denoise
            case .clarity: return clarity
            case .deblock: return deblock
            case .faceDetail: return faceDetail
            case .grain: return grain
            case .vignette: return vignette
            case .halation: return halation
            }
        }
        set {
            let value = newValue.isFinite
                ? min(max(newValue, key.range.lowerBound), key.range.upperBound)
                : key.neutral
            switch key {
            case .exposure: exposure = value
            case .brightness: brightness = value
            case .contrast: contrast = value
            case .saturation: saturation = value
            case .vibrance: vibrance = value
            case .temperature: temperature = value
            case .tint: tint = value
            case .highlights: highlights = value
            case .shadows: shadows = value
            case .whites: whites = value
            case .blacks: blacks = value
            case .gamma: gamma = value
            case .hue: hue = value
            case .sharpness: sharpness = value
            case .denoise: denoise = value
            case .clarity: clarity = value
            case .deblock: deblock = value
            case .faceDetail: faceDetail = value
            case .grain: grain = value
            case .vignette: vignette = value
            case .halation: halation = value
            }
        }
    }

    public mutating func reset(_ key: AdjustmentKey) { self[key] = key.neutral }

    public var isNeutral: Bool { AdjustmentKey.allCases.allSatisfy { self[$0] == $0.neutral } }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        for key in AdjustmentKey.allCases {
            if let value = try container.decodeIfPresent(Float.self, forKey: Key(key.rawValue)) {
                self[key] = value
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        for key in AdjustmentKey.allCases {
            try container.encode(self[key], forKey: Key(key.rawValue))
        }
    }
}

/// Manual red/blue channel alignment, in display pixels (software compensation only).
/// Correction for lenses that bend the picture near their rim. The middle is left untouched.
public struct LensFit: Codable, Equatable, Sendable {
    public static let edgeRange: ClosedRange<Float> = -0.06...0.2
    public static let startRange: ClosedRange<Float> = 0.2...0.8
    /// The distance from the centre to a 16:9 corner, in half screen widths.
    static let corner: Float = 1.147

    /// Above 0 pulls the rim inwards, for lenses that stretch it outwards.
    public var edge: Float = 0
    /// Where the correction begins: 0 is the centre and 1 the left and right edges.
    public var start: Float = 0.55
    /// Width of the fade to black at each side, as a fraction of the screen.
    public var fade: Float = 0

    public init() {}

    public var repaired: LensFit {
        var fit = self
        fit.edge = edge.isFinite ? min(max(edge, Self.edgeRange.lowerBound), Self.edgeRange.upperBound) : 0
        fit.start = start.isFinite ? min(max(start, Self.startRange.lowerBound), Self.startRange.upperBound) : 0.55
        fit.fade = fade.isFinite ? min(max(fade, 0), 0.2) : 0
        return fit
    }

    /// Same formula as nx_lens_scale in ColorMath.h and in page.js.
    public func scale(at radius: Float) -> Float {
        let t = max(radius - start, 0) / (Self.corner - start)
        return 1 + edge * t * t
    }
}

public struct ChannelCorrection: Codable, Equatable, Sendable {
    public static let range: ClosedRange<Float> = -10...10

    public var redX: Float = 0
    public var redY: Float = 0
    public var blueX: Float = 0
    public var blueY: Float = 0
    public var redRadial: Float = 0
    public var blueRadial: Float = 0
    /// The same for the inner part of the screen; the values above count at its edge.
    public var redInner: Float = 0
    public var blueInner: Float = 0
    /// 0 treats all sides alike. 1 is for lenses that show nothing at the top and more towards the sides and bottom.
    public var top: Float = 0

    public init() {}

    private enum CodingKeys: String, CodingKey { case redX, redY, blueX, blueY, redRadial, blueRadial, redInner, blueInner, top }

    /// Settings saved by earlier versions do not have every value.
    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        redX = try saved.decodeIfPresent(Float.self, forKey: .redX) ?? 0
        redY = try saved.decodeIfPresent(Float.self, forKey: .redY) ?? 0
        blueX = try saved.decodeIfPresent(Float.self, forKey: .blueX) ?? 0
        blueY = try saved.decodeIfPresent(Float.self, forKey: .blueY) ?? 0
        redRadial = try saved.decodeIfPresent(Float.self, forKey: .redRadial) ?? 0
        blueRadial = try saved.decodeIfPresent(Float.self, forKey: .blueRadial) ?? 0
        // Earlier versions had one value from the middle to the edge.
        redInner = try saved.decodeIfPresent(Float.self, forKey: .redInner) ?? redRadial
        blueInner = try saved.decodeIfPresent(Float.self, forKey: .blueInner) ?? blueRadial
        top = try saved.decodeIfPresent(Float.self, forKey: .top) ?? 0
    }

    /// Which way, and how much, the lens spreads colours at a place on the glasses, in half screen widths from
    /// the middle with y downwards. Same formula as nx_fringe in ColorMath.h and fringe in page.js.
    public func direction(x: Float, y: Float) -> (x: Float, y: Float) {
        let t = min(max((y + 0.6) / 0.6, 0), 1)
        let weight = 1 + (t * t * (3 - 2 * t) - 1) * top
        return (x * weight, (y + 0.25 * top) * weight)
    }

    /// 0 in the inner part of the screen and 1 at its edge. Same formula as nx_rim in ColorMath.h and rim in page.js.
    public static func rim(x: Float, y: Float) -> Float {
        let t = min(max((max(abs(x), abs(y) / 0.6) - 0.4) / 0.5, 0), 1)
        return t * t * (3 - 2 * t)
    }

    public func red(x: Float, y: Float) -> (x: Float, y: Float) {
        let way = direction(x: x, y: y)
        let amount = redInner + (redRadial - redInner) * Self.rim(x: x, y: y)
        return (redX + way.x * amount, redY + way.y * amount)
    }

    public func blue(x: Float, y: Float) -> (x: Float, y: Float) {
        let way = direction(x: x, y: y)
        let amount = blueInner + (blueRadial - blueInner) * Self.rim(x: x, y: y)
        return (blueX + way.x * amount, blueY + way.y * amount)
    }

    public var isOff: Bool {
        redX == 0 && redY == 0 && blueX == 0 && blueY == 0 && redRadial == 0 && blueRadial == 0
            && redInner == 0 && blueInner == 0
    }
}
