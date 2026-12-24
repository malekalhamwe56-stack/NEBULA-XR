import Foundation

/// Colour correction for one of the four triangles between the middle of the glasses and a side.
/// Values are display pixels along the line from the middle: above 0 moves the colour outwards.
public struct FringeSide: Codable, Equatable, Sendable {
    public var blueInner: Float = 0
    public var blueEdge: Float = 0
    public var redInner: Float = 0
    public var redEdge: Float = 0
    /// Where the inner values count in full: 0 is the middle of the glasses, 1 the edge.
    public var middle: Float = 0.5

    public init(blueInner: Float = 0, blueEdge: Float = 0, redInner: Float = 0, redEdge: Float = 0, middle: Float = 0.5) {
        self.blueInner = blueInner
        self.blueEdge = blueEdge
        self.redInner = redInner
        self.redEdge = redEdge
        self.middle = middle
    }

    public var isOff: Bool { blueInner == 0 && blueEdge == 0 && redInner == 0 && redEdge == 0 }

    public func scaled(_ factor: Float) -> FringeSide {
        FringeSide(blueInner: blueInner * factor, blueEdge: blueEdge * factor,
                   redInner: redInner * factor, redEdge: redEdge * factor, middle: middle)
    }

    var numbers: [Float] { [blueInner, blueEdge, redInner, redEdge, middle] }
}

/// Moves red and blue so that the lens brings the colours together again.
public struct ChannelCorrection: Codable, Equatable, Sendable {
    /// In the order of the picture on the settings page: 1 top, 2 right, 3 bottom, 4 left.
    public enum Side: Int, CaseIterable, Sendable {
        case top, right, bottom, left

        public var opposite: Side { Side(rawValue: (rawValue + 2) % 4)! }
    }

    public static let range: ClosedRange<Float> = -10...10
    public static let sideRange: ClosedRange<Float> = -6...6
    public static let middleRange: ClosedRange<Float> = 0.15...0.85
    public static let centreRange: ClosedRange<Float> = -0.3...0.3
    /// Half the height of the glasses' picture (16:10) in half screen widths.
    static let height: Float = 0.625

    /// The same everywhere on the glasses.
    public var redX: Float = 0
    public var redY: Float = 0
    public var blueX: Float = 0
    public var blueY: Float = 0

    public var sides = [FringeSide](repeating: FringeSide(), count: 4)
    /// How far a triangle reaches into the ones beside it: 0 is a hard border, 1 all the way.
    public var blend: Float = 0.35
    /// Where the four triangles meet, in half screen widths from the middle, y downwards.
    public var centreX: Float = 0
    public var centreY: Float = 0

    public init() {}

    public subscript(side: Side) -> FringeSide {
        get { sides[side.rawValue] }
        set { sides[side.rawValue] = newValue }
    }

    private enum CodingKeys: String, CodingKey { case redX, redY, blueX, blueY, sides, blend, centreX, centreY }
    private enum OldKeys: String, CodingKey { case redRadial, blueRadial, redInner, blueInner, top }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        redX = try saved.decodeIfPresent(Float.self, forKey: .redX) ?? 0
        redY = try saved.decodeIfPresent(Float.self, forKey: .redY) ?? 0
        blueX = try saved.decodeIfPresent(Float.self, forKey: .blueX) ?? 0
        blueY = try saved.decodeIfPresent(Float.self, forKey: .blueY) ?? 0
        blend = try saved.decodeIfPresent(Float.self, forKey: .blend) ?? 0.35
        centreX = try saved.decodeIfPresent(Float.self, forKey: .centreX) ?? 0
        centreY = try saved.decodeIfPresent(Float.self, forKey: .centreY) ?? 0
        if let four = try saved.decodeIfPresent([FringeSide].self, forKey: .sides), four.count == 4 {
            sides = four
            return
        }
        // Earlier versions had one set for the whole screen.
        let old = try decoder.container(keyedBy: OldKeys.self)
        let red = try old.decodeIfPresent(Float.self, forKey: .redRadial) ?? 0
        let blue = try old.decodeIfPresent(Float.self, forKey: .blueRadial) ?? 0
        sides = Self.sides(blueInner: try old.decodeIfPresent(Float.self, forKey: .blueInner) ?? blue, blueEdge: blue,
                           redInner: try old.decodeIfPresent(Float.self, forKey: .redInner) ?? red, redEdge: red,
                           lessAtTop: try old.decodeIfPresent(Float.self, forKey: .top) ?? 0)
    }

    /// Four sides that look like the single set of earlier versions, where an amount grew with the distance.
    public static func sides(blueInner: Float, blueEdge: Float, redInner: Float, redEdge: Float,
                             lessAtTop: Float) -> [FringeSide] {
        func side(_ half: Float, _ full: Float) -> FringeSide {
            FringeSide(blueInner: blueInner * half, blueEdge: blueEdge * full,
                       redInner: redInner * half, redEdge: redEdge * full)
        }
        let lower = 0.25 * lessAtTop
        return [side(0.31 * (1 - lessAtTop), height * (1 - lessAtTop)), side(0.5, 1),
                side(0.31 + lower, height + lower), side(0.5, 1)]
    }

    /// Everything the shaders need: five numbers for each side, then the blend and the centre.
    public var numbers: [Float] { sides.flatMap(\.numbers) + [blend, centreX, centreY] }

    /// The way outwards at a place, and how many pixels red and blue move along it. The place is in half screen
    /// widths from the middle, y downwards. Same formula as nx_spread in ColorMath.h and spread in page.js.
    public func spread(x: Float, y: Float) -> (x: Float, y: Float, red: Float, blue: Float) {
        let dx = x - centreX, dy = y - centreY
        let along = [-dy / (Self.height + centreY), dx / (1 - centreX), dy / (Self.height - centreY), -dx / (1 + centreX)]
        let far = along.max() ?? 0, length = (dx * dx + dy * dy).squareRoot()
        guard far > 0.0001, length > 0.0001 else { return (0, 0, 0, 0) }
        let at = min(far, 1)
        var red: Float = 0, blue: Float = 0, total: Float = 0
        for (side, value) in zip(sides, along) {
            let t = min(max(1 - (far - value) / (max(blend, 0.01) * far), 0), 1)
            let weight = t * t * (3 - 2 * t)
            func amount(_ inner: Float, _ edge: Float) -> Float {
                at < side.middle ? inner * at / side.middle : inner + (edge - inner) * (at - side.middle) / (1 - side.middle)
            }
            red += weight * amount(side.redInner, side.redEdge)
            blue += weight * amount(side.blueInner, side.blueEdge)
            total += weight
        }
        return (dx / length, dy / length, red / total, blue / total)
    }

    public func red(x: Float, y: Float) -> (x: Float, y: Float) {
        let way = spread(x: x, y: y)
        return (redX + way.x * way.red, redY + way.y * way.red)
    }

    public func blue(x: Float, y: Float) -> (x: Float, y: Float) {
        let way = spread(x: x, y: y)
        return (blueX + way.x * way.blue, blueY + way.y * way.blue)
    }

    public var isOff: Bool {
        redX == 0 && redY == 0 && blueX == 0 && blueY == 0 && sides.allSatisfy(\.isOff)
    }
}
