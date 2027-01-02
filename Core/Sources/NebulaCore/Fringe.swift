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

/// Colour correction for one of the 20 squares. Display pixels; right and down are above 0.
public struct FringeCell: Codable, Equatable, Sendable {
    public var blueX: Float = 0
    public var blueY: Float = 0
    public var redX: Float = 0
    public var redY: Float = 0

    public init(blueX: Float = 0, blueY: Float = 0, redX: Float = 0, redY: Float = 0) {
        self.blueX = blueX
        self.blueY = blueY
        self.redX = redX
        self.redY = redY
    }

    public var isOff: Bool { self == FringeCell() }
    /// The same on the other half of the glasses, left and right changed over.
    public var mirrored: FringeCell { FringeCell(blueX: 0 - blueX, blueY: blueY, redX: 0 - redX, redY: redY) }
    public func scaled(_ factor: Float) -> FringeCell {
        FringeCell(blueX: blueX * factor, blueY: blueY * factor, redX: redX * factor, redY: redY * factor)
    }
    var numbers: [Float] { [blueX, blueY, redX, redY] }
}

/// Moves red and blue so that the lens brings the colours together again.
public struct ChannelCorrection: Codable, Equatable, Sendable {
    /// In the order of the picture on the settings page: 1 top, 2 right, 3 bottom, 4 left.
    public enum Side: Int, CaseIterable, Sendable {
        case top, right, bottom, left

        public var opposite: Side { Side(rawValue: (rawValue + 2) % 4)! }
    }

    public static let range: ClosedRange<Float> = -10...10
    public static let sideRange: ClosedRange<Float> = -12...12
    public static let middleRange: ClosedRange<Float> = 0.15...0.85
    public static let brightRange: ClosedRange<Float> = 0.1...1
    public static let centreRange: ClosedRange<Float> = -0.3...0.3
    /// Half the height of the glasses' picture (16:10) in half screen widths.
    public static let height: Float = 0.625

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

    /// An even change from the edge to the middle in every triangle. The inner values are then not used.
    public var even = true
    /// How much of a side's strength counts at the edge and in the middle, while the change is even.
    public var atEdge: Float = 1
    public var atMiddle: Float = 0

    /// How much counts for dark colours; bright ones always get all of it.
    public var onDark: Float = 0
    /// The brightness, 0...1, from which a colour is bright.
    public var brightFrom: Float = 0.6

    /// The radial values of the 20 squares, in the same order as the squares themselves.
    public var rounds = [Round](repeating: Round(), count: columns * rows)
    /// How softly a square's radial values go over into the ones beside it. 0 keeps each to itself.
    public var roundBlend: Float = 0
    /// Radial values of a square around its own middle: both sides, and top and bottom, move by the same amount.
    /// Neither the lens nor the circles have a say in them. They come on top of the ones above.
    public var own = [Round](repeating: Round(), count: columns * rows)
    /// How much of the radial values counts in each circle, from the innermost to all that lies outside.
    public var rings: [Float] = [0, 0.3, 0.5, 1]
    /// Where the three circles end, in half screen widths from the middle.
    public var ringBorders: [Float] = [0.2, 0.42, 0.69]
    /// 0 makes a sharp step from circle to circle, 1 the gentlest.
    public var ringSoftness: Float = 0.6

    /// Half the height of the picture in half screen widths, as the glasses show it now. Never saved.
    public var tall: Float = ChannelCorrection.height

    /// Squares on top of the radial values, five in a row and four rows, from the top left.
    public static let columns = 5
    public static let rows = 4
    public var cells = [FringeCell](repeating: FringeCell(), count: columns * rows)
    /// How softly a square goes over into the ones beside it: 0 is a hard border.
    public var cellBlend: Float = 0.7
    /// Around the middle of the lens the squares fade out over this distance, in half screen widths.
    public var quiet: Float = 0.15

    /// The sliders of BeastPlay for the whole glasses. While they are on, they alone correct the colours.
    public var sliders = FringeSliders.beastPlay
    public var slidersOn = false

    /// Where the middle of the lens is on the picture right now, in half screen widths. Never saved.
    public var offsetX: Float = 0
    public var offsetY: Float = 0

    public init() {}

    /// What the glasses show: everything here, or the sliders and nothing else. As in BeastPlay, those count
    /// for dark colours just as much as for bright ones.
    public var inUse: ChannelCorrection {
        guard slidersOn else { return self }
        var value = ChannelCorrection()
        value.sliders = sliders
        value.slidersOn = true
        value.onDark = 1
        value.tall = tall
        value.offsetX = offsetX
        value.offsetY = offsetY
        return value
    }

    /// Same formula as nx_bright in ColorMath.h and bright in page.js.
    public func share(brightness: Float) -> Float {
        let t = min(max((brightness - 0.2 * brightFrom) / (0.8 * max(brightFrom, 0.05)), 0), 1)
        return onDark + (1 - onDark) * t * t * (3 - 2 * t)
    }

    /// The sides as they are drawn.
    private var drawn: [FringeSide] {
        guard even else { return sides }
        return sides.map { side in
            let half = (atEdge + atMiddle) / 2
            return FringeSide(blueInner: side.blueEdge * half, blueEdge: side.blueEdge * atEdge,
                              redInner: side.redEdge * half, redEdge: side.redEdge * atEdge)
        }
    }

    /// The amount in the middle, compared with the one at the edge.
    private var middleShare: Float { even ? atMiddle / max(atEdge, 0.01) : 0 }

    /// Blue and red along the line from the middle, for each of the 20 squares. The circles say
    /// how much of it counts where. Above 0 is outwards. They are added to the squares.
    public struct Round: Codable, Equatable, Sendable {
        /// Left and right.
        public var blue: Float
        public var red: Float
        public var green: Float
        /// Up and down.
        public var blueTall: Float
        public var redTall: Float
        public var greenTall: Float

        /// Without values of its own, up and down gets the same as left and right.
        public init(blue: Float = 0, red: Float = 0, green: Float = 0,
                    blueTall: Float? = nil, redTall: Float? = nil, greenTall: Float? = nil) {
            self.blue = blue
            self.red = red
            self.green = green
            self.blueTall = blueTall ?? blue
            self.redTall = redTall ?? red
            self.greenTall = greenTall ?? green
        }

        /// Earlier versions had one value for both ways.
        public init(from decoder: Decoder) throws {
            let saved = try decoder.container(keyedBy: CodingKeys.self)
            self.init(blue: try saved.decodeIfPresent(Float.self, forKey: .blue) ?? 0,
                      red: try saved.decodeIfPresent(Float.self, forKey: .red) ?? 0,
                      green: try saved.decodeIfPresent(Float.self, forKey: .green) ?? 0,
                      blueTall: try saved.decodeIfPresent(Float.self, forKey: .blueTall),
                      redTall: try saved.decodeIfPresent(Float.self, forKey: .redTall),
                      greenTall: try saved.decodeIfPresent(Float.self, forKey: .greenTall))
        }

        /// Red, green and blue sideways, then up and down, each with an empty fourth place.
        var numbers: [Float] { [red, green, blue, 0, redTall, greenTall, blueTall, 0] }
    }

    /// The first one for all squares.
    public var radialBlue: Float {
        get { rounds[0].blue }
        set {
            for index in rounds.indices {
                rounds[index].blue = newValue
                rounds[index].blueTall = newValue
            }
        }
    }
    public var radialRed: Float {
        get { rounds[0].red }
        set {
            for index in rounds.indices {
                rounds[index].red = newValue
                rounds[index].redTall = newValue
            }
        }
    }

    /// The circles' borders in rising order, and half the width of the soft step between two circles.
    private var circles: (borders: [Float], step: Float) {
        let first = max(ringBorders[0], 0.02), second = max(ringBorders[1], first + 0.02), third = max(ringBorders[2], second + 0.02)
        return ([first, second, third], max(ringSoftness * 0.5 * min(first, second - first, third - second), 0.0005))
    }

    /// How much of the radial values counts at this distance from the middle, by its circle.
    public func ring(at distance: Float) -> Float {
        let (borders, step) = circles
        var share = rings[0]
        for index in 0..<3 {
            let t = min(max((distance - borders[index] + step) / (2 * step), 0), 1)
            share += (rings[index + 1] - rings[index]) * t * t * (3 - 2 * t)
        }
        return share
    }

    /// Which two squares lie around a place, and how much of the second counts.
    private func part(_ at: Float, _ count: Int, _ blend: Float) -> (first: Int, share: Float) {
        let place = min(max(at * Float(count) - 0.5, 0), Float(count - 1))
        let first = min(Int(place), count - 2)
        let t = min(max((place - Float(first) - 0.5) / max(blend, 0.01) + 0.5, 0), 1)
        return (first, t * t * (3 - 2 * t))
    }

    /// The square a place lies in and how far it is moved away from the square's middle, -1...1: nothing in the middle,
    /// all of it near the border. At the border itself it goes back to nothing, so that two squares never tear the
    /// picture between them; at the edge of the screen it stays. Same formula as nx_wave in ColorMath.h.
    private func wave(_ place: Float, _ count: Int) -> (square: Int, share: Float) {
        let square = min(max(Int(place.rounded(.down)), 0), count - 1)
        let from = min(max((place - Float(square)) * 2 - 1, -1), 1), away = abs(from)
        let rise = min(away / 0.85, 1)
        let edge = from < 0 ? square == 0 : square == count - 1
        let t = min(max((1 - away) / 0.15, 0), 1)
        return (square, (from < 0 ? -1 : 1) * rise * (edge ? 1 : t * t * (3 - 2 * t)))
    }

    /// How many pixels the squares' own radial values move the colours to the right and down.
    public func around(x: Float, y: Float) -> (red: SIMD2<Float>, green: SIMD2<Float>, blue: SIMD2<Float>) {
        guard hasOwn else { return (.zero, .zero, .zero) }
        let left = (x + 1) / 2, top = (y / tall + 1) / 2
        let column = wave(left * Float(Self.columns), Self.columns), row = wave(top * Float(Self.rows), Self.rows)
        let across = part(left, Self.columns, 0.1), down = part(top, Self.rows, 0.1)
        func moved(_ side: KeyPath<Round, Float>, _ upright: KeyPath<Round, Float>) -> SIMD2<Float> {
            let first = down.first * Self.columns + column.square, second = row.square * Self.columns + across.first
            let sideways = own[first][keyPath: side] * (1 - down.share) + own[first + Self.columns][keyPath: side] * down.share
            let vertical = own[second][keyPath: upright] * (1 - across.share) + own[second + 1][keyPath: upright] * across.share
            return SIMD2(sideways * column.share, vertical * row.share)
        }
        return (moved(\.red, \.redTall), moved(\.green, \.greenTall), moved(\.blue, \.blueTall))
    }

    /// How many pixels the radial values move the colours outwards at a place: sideways by the x and up or down by the y
    /// of each. Same formula as nx_radial in ColorMath.h and radial in page.js.
    public func radial(x: Float, y: Float) -> (red: SIMD2<Float>, green: SIMD2<Float>, blue: SIMD2<Float>) {
        let far = ring(at: (x * x + y * y).squareRoot())
        let across = part((x + 1) / 2, Self.columns, roundBlend), down = part((y / tall + 1) / 2, Self.rows, roundBlend)
        let first = down.first * Self.columns + across.first
        func mixed(_ value: (Round) -> SIMD2<Float>) -> SIMD2<Float> {
            let upper = value(rounds[first]) * (1 - across.share) + value(rounds[first + 1]) * across.share
            let lower = value(rounds[first + Self.columns]) * (1 - across.share)
                + value(rounds[first + Self.columns + 1]) * across.share
            return (upper * (1 - down.share) + lower * down.share) * far
        }
        return (mixed { SIMD2($0.red, $0.redTall) }, mixed { SIMD2($0.green, $0.greenTall) },
                mixed { SIMD2($0.blue, $0.blueTall) })
    }

    /// The same as moves on the glasses.
    private func outwards(_ amount: SIMD2<Float>, x: Float, y: Float) -> (x: Float, y: Float) {
        let away = (x * x + y * y).squareRoot()
        guard away > 0.0001 else { return (0, 0) }
        return (x / away * amount.x, y / away * amount.y)
    }

    /// Without values that are no numbers, which cannot be saved.
    public var finite: ChannelCorrection {
        func fine(_ value: Float, _ other: Float = 0) -> Float { value.isFinite ? value : other }
        var value = self
        value.redX = fine(redX)
        value.redY = fine(redY)
        value.blueX = fine(blueX)
        value.blueY = fine(blueY)
        value.blend = fine(blend, 0.35)
        value.centreX = fine(centreX)
        value.centreY = fine(centreY)
        value.atEdge = fine(atEdge, 1)
        value.atMiddle = fine(atMiddle)
        value.onDark = fine(onDark)
        value.brightFrom = fine(brightFrom, 0.6)
        value.cellBlend = fine(cellBlend, 0.7)
        value.quiet = fine(quiet, 0.15)
        value.offsetX = 0
        value.offsetY = 0
        value.roundBlend = fine(roundBlend)
        value.rings = rings.map { fine($0) }
        value.ringBorders = zip(ringBorders, [0.2, 0.42, 0.69] as [Float]).map { fine($0, $1) }
        value.ringSoftness = fine(ringSoftness, 0.6)
        value.tall = Self.height
        func whole(_ all: [Round]) -> [Round] {
            all.map { Round(blue: fine($0.blue), red: fine($0.red), green: fine($0.green), blueTall: fine($0.blueTall),
                            redTall: fine($0.redTall), greenTall: fine($0.greenTall)) }
        }
        value.rounds = whole(rounds)
        value.own = whole(own)
        value.cells = cells.map {
            FringeCell(blueX: fine($0.blueX), blueY: fine($0.blueY), redX: fine($0.redX), redY: fine($0.redY))
        }
        value.sliders = sliders.finite
        value.sides = sides.map {
            FringeSide(blueInner: fine($0.blueInner), blueEdge: fine($0.blueEdge), redInner: fine($0.redInner),
                       redEdge: fine($0.redEdge), middle: fine($0.middle, 0.5))
        }
        return value
    }

    /// The four quarters of an earlier version as squares. The column in the middle lay in two of them, so it gets
    /// the mean of both.
    private static func squares(from quarters: [Round]) -> [Round] {
        (0..<columns * rows).map { index in
            let row = index / columns < rows / 2 ? 0 : 2, column = index % columns
            let left = quarters[row], right = quarters[row + 1]
            if column < columns / 2 { return left }
            if column > columns / 2 { return right }
            func mean(_ value: (Round) -> Float) -> Float { (value(left) + value(right)) / 2 }
            return Round(blue: mean(\.blue), red: mean(\.red), green: mean(\.green), blueTall: mean(\.blueTall),
                         redTall: mean(\.redTall), greenTall: mean(\.greenTall))
        }
    }

    /// The triangles of earlier versions as squares: each square gets what its middle had.
    public var intoSquares: ChannelCorrection {
        var value = self
        for index in cells.indices {
            let x = (Float(index % Self.columns) + 0.5) * 2 / Float(Self.columns) - 1
            let y = ((Float(index / Self.columns) + 0.5) * 2 / Float(Self.rows) - 1) * Self.height
            let way = spread(x: x + offsetX, y: y + offsetY)
            func inside(_ amount: Float) -> Float {
                min(max((amount * 20).rounded() / 20, Self.sideRange.lowerBound), Self.sideRange.upperBound)
            }
            value.cells[index].blueX = inside(cells[index].blueX + way.x * way.blue)
            value.cells[index].blueY = inside(cells[index].blueY + way.y * way.blue)
            value.cells[index].redX = inside(cells[index].redX + way.x * way.red)
            value.cells[index].redY = inside(cells[index].redY + way.y * way.red)
        }
        value.sides = [FringeSide](repeating: FringeSide(), count: 4)
        return value
    }

    /// Every side the other way: what went outwards goes inwards by the same amount.
    public var reversed: ChannelCorrection {
        var value = self
        value.sides = sides.map { $0.scaled(-1) }
        return value
    }

    public subscript(side: Side) -> FringeSide {
        get { sides[side.rawValue] }
        set { sides[side.rawValue] = newValue }
    }

    private enum CodingKeys: String, CodingKey { case redX, redY, blueX, blueY, sides, blend, centreX, centreY, even, atEdge, atMiddle, onDark, brightFrom, cells, cellBlend, quiet, rounds, own, roundBlend = "quarterBlend", rings, ringBorders, ringSoftness, sliders, slidersOn }
    private enum OldKeys: String, CodingKey { case redRadial, blueRadial, redInner, blueInner, top, quarters }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        redX = try saved.decodeIfPresent(Float.self, forKey: .redX) ?? 0
        redY = try saved.decodeIfPresent(Float.self, forKey: .redY) ?? 0
        blueX = try saved.decodeIfPresent(Float.self, forKey: .blueX) ?? 0
        blueY = try saved.decodeIfPresent(Float.self, forKey: .blueY) ?? 0
        blend = try saved.decodeIfPresent(Float.self, forKey: .blend) ?? 0.35
        centreX = try saved.decodeIfPresent(Float.self, forKey: .centreX) ?? 0
        centreY = try saved.decodeIfPresent(Float.self, forKey: .centreY) ?? 0
        even = try saved.decodeIfPresent(Bool.self, forKey: .even) ?? true
        atEdge = try saved.decodeIfPresent(Float.self, forKey: .atEdge) ?? 1
        atMiddle = try saved.decodeIfPresent(Float.self, forKey: .atMiddle) ?? 0
        onDark = try saved.decodeIfPresent(Float.self, forKey: .onDark) ?? 0
        brightFrom = try saved.decodeIfPresent(Float.self, forKey: .brightFrom) ?? 0.6
        cellBlend = try saved.decodeIfPresent(Float.self, forKey: .cellBlend) ?? 0.7
        quiet = try saved.decodeIfPresent(Float.self, forKey: .quiet) ?? 0.15
        if let all = try saved.decodeIfPresent([FringeCell].self, forKey: .cells), all.count == Self.columns * Self.rows {
            cells = all
        }
        if let four = try saved.decodeIfPresent([Float].self, forKey: .rings), four.count == 4 { rings = four }
        if let three = try saved.decodeIfPresent([Float].self, forKey: .ringBorders), three.count == 3 { ringBorders = three }
        ringSoftness = try saved.decodeIfPresent(Float.self, forKey: .ringSoftness) ?? 0.6
        roundBlend = try saved.decodeIfPresent(Float.self, forKey: .roundBlend) ?? 0
        if let all = try saved.decodeIfPresent(FringeSliders.self, forKey: .sliders), all.sides.count == 4 { sliders = all }
        slidersOn = try saved.decodeIfPresent(Bool.self, forKey: .slidersOn) ?? false
        if let all = try saved.decodeIfPresent([Round].self, forKey: .own), all.count == own.count { own = all }
        let kept = try saved.decodeIfPresent([Round].self, forKey: .rounds)
        let quarters = try decoder.container(keyedBy: OldKeys.self).decodeIfPresent([Round].self, forKey: .quarters)
        if let kept, kept.count == rounds.count {
            rounds = kept
        } else if let quarters, quarters.count == 4 {
            rounds = Self.squares(from: quarters)
        }
        if let four = try saved.decodeIfPresent([FringeSide].self, forKey: .sides), four.count == 4 {
            // Before there were rounds, one radial value stood in all four sides.
            if kept == nil, quarters == nil, let one = four.first, !one.isOff, four.allSatisfy({ $0 == one }) {
                rounds = [Round](repeating: Round(blue: one.blueEdge, red: one.redEdge), count: rounds.count)
                return
            }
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

    /// Everything the shaders need besides the squares: the softness of the radial values, the share on dark colours,
    /// the brightness that counts as bright, the middle of the lens, the softness, quiet part and use of the squares,
    /// the height of the picture, the circles (three borders, four shares and the step between them), and the use of
    /// the radial values, around the lens and around each square: 1 for red and blue, 2 with green. Last the use of
    /// the sliders for the whole glasses.
    public var numbers: [Float] {
        func use(_ all: [Round]) -> Float {
            all.contains { $0.green != 0 || $0.greenTall != 0 } ? 2 : all.contains { $0 != Round() } ? 1 : 0
        }
        let whole: Float = slidersOn && !sliders.isOff ? 1 : 0
        return [roundBlend, onDark, max(brightFrom, 0.05), offsetX, offsetY, cellBlend, max(quiet, 0.001), hasCells ? 1 : 0, tall]
            + circles.borders + rings + [circles.step, use(rounds), use(own), whole]
    }
    public static let numberCount = 20

    public var hasRounds: Bool { !rounds.allSatisfy { $0 == Round() } }
    public var hasOwn: Bool { !own.allSatisfy { $0 == Round() } }
    public var hasCells: Bool { !cells.allSatisfy(\.isOff) }
    /// Four numbers for each square: blue right and down, red right and down. Then eight for each one's radial values
    /// around the lens, and eight for those around its own middle. Last the 24 of the sliders.
    public var cellNumbers: [Float] {
        let whole = slidersOn ? sliders.numbers : [Float](repeating: 0, count: FringeSliders.numberCount)
        let squares: [Float] = cells.flatMap(\.numbers) + rounds.flatMap(\.numbers) + own.flatMap(\.numbers)
        return squares + whole
    }
    public static let cellNumberCount = columns * rows * 20 + FringeSliders.numberCount

    /// What the squares add at a place seen from the middle of the lens.
    /// Same formula as nx_cells in ColorMath.h and squares in page.js.
    public func squares(x: Float, y: Float) -> FringeCell {
        guard hasCells else { return FringeCell() }
        let across = part((x + 1) / 2, Self.columns, cellBlend), down = part((y / tall + 1) / 2, Self.rows, cellBlend)
        let near = min((x * x + y * y).squareRoot() / max(quiet, 0.001), 1), outside = near * near * (3 - 2 * near)
        var sum = [Float](repeating: 0, count: 4)
        for (row, rowShare) in [(down.first, 1 - down.share), (down.first + 1, down.share)] {
            for (column, columnShare) in [(across.first, 1 - across.share), (across.first + 1, across.share)] {
                let values = cells[row * Self.columns + column].numbers
                for i in 0..<4 { sum[i] += values[i] * rowShare * columnShare * outside }
            }
        }
        return FringeCell(blueX: sum[0], blueY: sum[1], redX: sum[2], redY: sum[3])
    }

    /// The way outwards at a place, and how many pixels red and blue move along it. The place is in half screen
    /// widths from the middle, y downwards. Only for the triangles of earlier versions, before they become squares.
    public func spread(x: Float, y: Float) -> (x: Float, y: Float, red: Float, blue: Float) {
        let dx = x - offsetX - centreX, dy = y - offsetY - centreY
        let along = [-dy / (Self.height + centreY), dx / (1 - centreX), dy / (Self.height - centreY), -dx / (1 + centreX)]
        let far = along.max() ?? 0, length = (dx * dx + dy * dy).squareRoot()
        guard far > 0.0001, length > 0.0001 else { return (0, 0, 0, 0) }
        let at = min(far, 1), share = middleShare
        var red: Float = 0, blue: Float = 0, total: Float = 0
        for (side, value) in zip(drawn, along) {
            let t = min(max(1 - (far - value) / (max(blend, 0.01) * far), 0), 1)
            let weight = t * t * (3 - 2 * t)
            func amount(_ inner: Float, _ edge: Float) -> Float {
                at < side.middle ? edge * share + (inner - edge * share) * at / side.middle : inner + (edge - inner) * (at - side.middle) / (1 - side.middle)
            }
            red += weight * amount(side.redInner, side.redEdge)
            blue += weight * amount(side.blueInner, side.blueEdge)
            total += weight
        }
        return (dx / length, dy / length, red / total, blue / total)
    }

    /// What the sliders for the whole glasses add at a place, if they are on.
    private func bySliders(x: Float, y: Float) -> FringeCell {
        slidersOn ? sliders.move(x: x - offsetX, y: y - offsetY, tall: tall) : FringeCell()
    }

    public func red(x: Float, y: Float) -> (x: Float, y: Float) {
        let way = spread(x: x, y: y)
        let more = squares(x: x - offsetX, y: y - offsetY)
        let round = outwards(radial(x: x - offsetX, y: y - offsetY).red, x: x - offsetX, y: y - offsetY)
        let own = around(x: x - offsetX, y: y - offsetY).red, slid = bySliders(x: x, y: y)
        return (redX + way.x * way.red + round.x + more.redX + own.x + slid.redX,
                redY + way.y * way.red + round.y + more.redY + own.y + slid.redY)
    }

    public func blue(x: Float, y: Float) -> (x: Float, y: Float) {
        let way = spread(x: x, y: y)
        let more = squares(x: x - offsetX, y: y - offsetY)
        let round = outwards(radial(x: x - offsetX, y: y - offsetY).blue, x: x - offsetX, y: y - offsetY)
        let own = around(x: x - offsetX, y: y - offsetY).blue, slid = bySliders(x: x, y: y)
        return (blueX + way.x * way.blue + round.x + more.blueX + own.x + slid.blueX,
                blueY + way.y * way.blue + round.y + more.blueY + own.y + slid.blueY)
    }

    /// Green only moves with the radial values.
    public func green(x: Float, y: Float) -> (x: Float, y: Float) {
        let round = outwards(radial(x: x - offsetX, y: y - offsetY).green, x: x - offsetX, y: y - offsetY)
        let own = around(x: x - offsetX, y: y - offsetY).green
        return (round.x + own.x, round.y + own.y)
    }

    public var isOff: Bool {
        if slidersOn { return sliders.isOff }
        return redX == 0 && redY == 0 && blueX == 0 && blueY == 0 && drawn.allSatisfy(\.isOff) && !hasCells
            && !hasRounds && !hasOwn
    }
}
