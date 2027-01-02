import Foundation

/// The colour fringe sliders of the owner's app BeastPlay, with its formula, so that numbers found there look the
/// same here. Display pixels: right and down are above 0, and so is outwards for the radial values.
public struct FringeSliders: Codable, Equatable, Sendable {
    public static let range: ClosedRange<Float> = -4...4
    /// Further than in BeastPlay, where 4 was not enough for the edges of the glasses.
    public static let radialRange: ClosedRange<Float> = -12...12
    public static let sideRange: ClosedRange<Float> = -6...6

    /// The same everywhere on the glasses.
    public var all = FringeCell()
    /// Nothing in the middle and the whole amount at the left and right edges.
    public var redRadial: Float = 0
    public var blueRadial: Float = 0
    /// On top of these for one side only, from nothing in the middle to all of it at that edge.
    /// In the order of ChannelCorrection.Side.
    public var sides = [FringeCell](repeating: FringeCell(), count: 4)

    public init(redRadial: Float = 0, blueRadial: Float = 0) {
        self.redRadial = redRadial
        self.blueRadial = blueRadial
    }

    /// What the owner had set in BeastPlay.
    public static let beastPlay = FringeSliders(redRadial: 2.8, blueRadial: -4)

    public subscript(side: ChannelCorrection.Side) -> FringeCell {
        get { sides[side.rawValue] }
        set { sides[side.rawValue] = newValue }
    }

    public var isOff: Bool { all.isOff && redRadial == 0 && blueRadial == 0 && sides.allSatisfy(\.isOff) }

    /// How far blue and red move at a place, in half screen widths from the middle, y downwards. tall is half the
    /// height of the picture in the same measure. Same formula as nx_sliders in ColorMath.h and sliders in page.js.
    public func move(x: Float, y: Float, tall: Float) -> FringeCell {
        let down = y / tall
        let shares: [Float] = [max(-down, 0), max(x, 0), max(down, 0), max(-x, 0)]
        var sum = all.numbers
        for (side, share) in zip(sides, shares) {
            let values = side.numbers
            for i in 0..<4 { sum[i] += values[i] * share }
        }
        return FringeCell(blueX: sum[0] + x * blueRadial, blueY: sum[1] + y * blueRadial,
                          redX: sum[2] + x * redRadial, redY: sum[3] + y * redRadial)
    }

    /// For the shaders: four numbers for everything, four for each side, and the radial blue and red.
    var numbers: [Float] {
        let radial: [Float] = [blueRadial, redRadial, 0, 0]
        return all.numbers + sides.flatMap(\.numbers) + radial
    }
    static let numberCount = 24

    /// Without values that are no numbers, which cannot be saved.
    var finite: FringeSliders {
        func fine(_ value: Float) -> Float { value.isFinite ? value : 0 }
        func whole(_ cell: FringeCell) -> FringeCell {
            FringeCell(blueX: fine(cell.blueX), blueY: fine(cell.blueY), redX: fine(cell.redX), redY: fine(cell.redY))
        }
        var value = FringeSliders(redRadial: fine(redRadial), blueRadial: fine(blueRadial))
        value.all = whole(all)
        value.sides = sides.map(whole)
        return value
    }
}
