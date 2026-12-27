import XCTest
@testable import NebulaCore

final class FringeTests: XCTestCase {
    func testTrianglesAtKnownPlaces() {
        var fringe = ChannelCorrection()
        fringe.sides = [FringeSide(blueInner: 0.5, blueEdge: -1, redInner: 0.25, redEdge: 2, middle: 0.4),
                        FringeSide(blueInner: -1, blueEdge: -3, redInner: 1, redEdge: 0.5, middle: 0.5),
                        FringeSide(blueInner: 2, blueEdge: 1, redInner: -1, redEdge: -2, middle: 0.6),
                        FringeSide(blueInner: -0.5, blueEdge: -2, redInner: 0.75, redEdge: 1.5, middle: 0.3)]
        fringe.blend = 0.5
        fringe.centreX = 0.1
        fringe.centreY = -0.05
        fringe.even = false
        let known: [[Float]] = [
            [0.9, 0.1, 0.9829, 0.1843, 0.6111, -2.5556],
            [-0.8, -0.5, -0.8944, -0.4472, 1.3866, -1.0837],
            [0, 0.6, -0.1521, 0.9884, -1.9074, 1.0926],
            [0.2, -0.6, 0.1789, -0.9839, 1.8732, -0.8913],
            [0.7, 0.5, 0.7372, 0.6757, -0.6224, -0.0690],
            [0.15, 0, 0.7071, 0.7071, -0.0329, 0.1152],
            [-1, 0.625, -0.8523, 0.5230, -0.2500, -0.5000],
        ]
        for k in known {
            let got = fringe.spread(x: k[0], y: k[1])
            XCTAssertEqual(got.x, k[2], accuracy: 0.002)
            XCTAssertEqual(got.y, k[3], accuracy: 0.002)
            XCTAssertEqual(got.red, k[4], accuracy: 0.002)
            XCTAssertEqual(got.blue, k[5], accuracy: 0.002)
        }
        XCTAssertEqual(fringe.numbers.count, ChannelCorrection.numberCount)
    }

    func testOneSideLeavesTheOthersAlone() {
        var fringe = ChannelCorrection()
        fringe.even = false
        fringe[.left].blueEdge = -2
        XCTAssertEqual(fringe.blue(x: -1, y: 0).x, 2, accuracy: 0.001)   // inwards, so to the right
        XCTAssertEqual(fringe.blue(x: -0.02, y: 0).x, 0, accuracy: 0.001)
        XCTAssertEqual(fringe.blue(x: 1, y: 0).x, 0)
        XCTAssertEqual(fringe.blue(x: 0, y: 0.6).y, 0)
        XCTAssertEqual(fringe.red(x: -1, y: 0).x, 0)
        // Near the border with the triangle below, the neighbour takes part; a hard border ends at once.
        let inside: Float = 0.625 * 0.9
        XCTAssertLessThan(abs(fringe.spread(x: -1, y: inside).blue), 1.99)
        fringe.blend = 0
        XCTAssertEqual(fringe.spread(x: -1, y: inside).blue, -2, accuracy: 0.001)
        XCTAssertEqual(fringe.spread(x: -0.85, y: 0.6).blue, 0, accuracy: 0.001)
    }

    func testEvenChangeFromEdgeToMiddle() {
        var fringe = ChannelCorrection()
        for side in ChannelCorrection.Side.allCases { fringe[side].blueEdge = 4 }
        for part: Float in [0.1, 0.25, 0.5, 0.75, 1] {
            XCTAssertEqual(fringe.spread(x: part, y: 0).blue, 4 * part, accuracy: 0.001)
            XCTAssertEqual(fringe.spread(x: -part, y: 0).blue, 4 * part, accuracy: 0.001)
            XCTAssertEqual(fringe.spread(x: 0, y: 0.625 * part).blue, 4 * part, accuracy: 0.001)
            XCTAssertEqual(fringe.spread(x: 0, y: -0.625 * part).blue, 4 * part, accuracy: 0.001)
        }
        fringe.atEdge = 0.8
        fringe.atMiddle = 0.2
        XCTAssertEqual(fringe.spread(x: 1, y: 0).blue, 3.2, accuracy: 0.001)
        XCTAssertEqual(fringe.spread(x: 0.5, y: 0).blue, 2, accuracy: 0.001)
        XCTAssertEqual(fringe.spread(x: 0.01, y: 0).blue, 0.824, accuracy: 0.001)
    }

    func testReversedGoesTheOtherWayEverywhere() {
        var fringe = ChannelCorrection()
        for side in ChannelCorrection.Side.allCases {
            fringe[side] = FringeSide(blueInner: -1, blueEdge: -2, redInner: 0.5, redEdge: 0.4, middle: 0.4)
        }
        for even in [true, false] {
            fringe.even = even
            for (x, y) in [(0.9, 0.1), (-0.9, 0.2), (0.1, 0.6), (0, -0.6), (0.4, 0)] as [(Float, Float)] {
                let one = fringe.spread(x: x, y: y), other = fringe.reversed.spread(x: x, y: y)
                XCTAssertEqual(one.red, -other.red, accuracy: 0.0001)
                XCTAssertEqual(one.blue, -other.blue, accuracy: 0.0001)
                XCTAssertNotEqual(one.blue, 0)
            }
        }
        XCTAssertEqual(fringe.reversed.reversed, fringe)
    }

    /// The same numbers are in shader_tests.cpp.
    func testSquaresAtKnownPlaces() {
        var fringe = ChannelCorrection()
        fringe.cellBlend = 0.6
        fringe.quiet = 0.3
        fringe.cells = (0..<20).map { i in
            let v = (0..<4).map { k in Float((i * 7 + k * 3) % 11 - 5) * 0.5 }
            return FringeCell(blueX: v[0], blueY: v[1], redX: v[2], redY: v[3])
        }
        let known: [[Float]] = [
            [-1, -0.625, -2.5000, -1.0000, 0.5000, 2.0000],
            [0.9, 0.1, 2.5000, -1.5000, 0.0000, 1.5000],
            [-0.35, 0.3, -2.0994, -0.5994, 0.9006, 0.1973],
            [0.1, 0.05, 0.2576, 0.7273, -0.4913, -0.0508],
            [0, 0, 0.0000, 0.0000, -0.0000, -0.0000],
            [0.55, -0.5, 2.0888, -0.7805, -0.4112, 1.0888],
            [1.4, 0.9, -2.0000, -0.5000, 1.0000, 2.5000],
        ]
        for k in known {
            let got = fringe.squares(x: k[0], y: k[1])
            XCTAssertEqual(got.blueX, k[2], accuracy: 0.002)
            XCTAssertEqual(got.blueY, k[3], accuracy: 0.002)
            XCTAssertEqual(got.redX, k[4], accuracy: 0.002)
            XCTAssertEqual(got.redY, k[5], accuracy: 0.002)
        }
        XCTAssertEqual(fringe.cellNumbers.count, ChannelCorrection.cellNumberCount)
    }

    /// Wherever the middle of the lens is, nothing moves there, not even at the edge of the picture.
    func testNothingInTheMiddleOfTheLens() throws {
        var fringe = ChannelCorrection()
        for side in ChannelCorrection.Side.allCases { fringe[side].blueEdge = 4 }
        fringe.cells = [FringeCell](repeating: FringeCell(blueX: 2, blueY: -1, redX: 1, redY: 3), count: 20)
        XCTAssertGreaterThan(abs(fringe.blue(x: 1, y: 0).x), 4)
        for (x, y) in [(1, 0), (-1, 0.3), (0, 0.625), (0.2, -0.4)] as [(Float, Float)] {
            fringe.offsetX = x
            fringe.offsetY = y
            XCTAssertEqual(fringe.blue(x: x, y: y).x, 0, accuracy: 0.001)
            XCTAssertEqual(fringe.blue(x: x, y: y).y, 0, accuracy: 0.001)
            XCTAssertEqual(fringe.red(x: x, y: y).y, 0, accuracy: 0.001)
        }
        let saved = try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(fringe))
        XCTAssertEqual(saved.offsetX, 0)
        XCTAssertEqual(saved.cells, fringe.cells)
    }

    func testTrianglesBecomeSquares() {
        var old = ChannelCorrection()
        for side in ChannelCorrection.Side.allCases {
            old[side].blueEdge = 3
            old[side].redEdge = -1
        }
        let new = old.intoSquares
        XCTAssertTrue(new.sides.allSatisfy(\.isOff))
        XCTAssertTrue(new.hasCells)
        for index in 0..<20 {
            let x = (Float(index % 5) + 0.5) * 0.4 - 1, y = ((Float(index / 5) + 0.5) * 0.5 - 1) * 0.625
            guard (x * x + y * y).squareRoot() > new.quiet else { continue }
            XCTAssertEqual(new.blue(x: x, y: y).x, old.blue(x: x, y: y).x, accuracy: 0.03)
            XCTAssertEqual(new.blue(x: x, y: y).y, old.blue(x: x, y: y).y, accuracy: 0.03)
            XCTAssertEqual(new.red(x: x, y: y).x, old.red(x: x, y: y).x, accuracy: 0.03)
        }
        XCTAssertEqual(new.intoSquares, new)
    }

    /// The same numbers are in shader_tests.cpp, so that the app and the shader cannot drift apart.
    func testRadialValuesAtKnownPlaces() {
        var fringe = ChannelCorrection()
        fringe.rounds = (0..<20).map { i in
            let v = (0..<6).map { k in Float((i * 7 + k * 3) % 11 - 5) * 0.25 }
            return .init(blue: v[0], red: v[1], green: v[2], blueTall: v[3], redTall: v[4], greenTall: v[5])
        }
        fringe.roundBlend = 0.4
        fringe.rings = [0.1, 0.3, 0.5, 0.9]
        let known: [[Float]] = [
            [0.9, 0.1, -0.6750, 0.0000, 1.1250, -1.1250, -0.4500, 0.6750],
            [-0.8, -0.5, -0.4500, 0.2250, -1.1250, -0.9000, -0.2250, 0.9000],
            [0, 0.5, -0.5000, -0.1250, 0.5000, 0.6250, -0.3750, 0.2500],
            [0.2, -0.36, -0.0874, 0.1766, 0.1292, -0.2772, 0.0075, -0.0399],
            [0.62, 0.05, -0.2238, 0.1512, 0.3411, -0.4475, -0.0988, 0.1033],
            [0.05, 0.02, 0.1116, -0.0884, 0.0366, 0.0616, -0.0647, -0.0134],
            [-1, 0.625, 0.9000, -0.9000, 0.2250, 0.4500, 1.1250, -0.2250],
            [1.4, -0.9, 0.9000, -0.9000, 0.2250, 0.4500, 1.1250, -0.2250],
            [0.17, 0.31, 0.0781, -0.1227, 0.1509, 0.2259, -0.1827, 0.0009],
        ]
        for k in known {
            let got = fringe.radial(x: k[0], y: k[1])
            for (value, want) in zip([got.red.x, got.green.x, got.blue.x, got.red.y, got.green.y, got.blue.y], k[2...]) {
                XCTAssertEqual(value, want, accuracy: 0.002)
            }
        }
        XCTAssertEqual(fringe.numbers.count, ChannelCorrection.numberCount)
        XCTAssertEqual(fringe.numbers[17], 2)
        XCTAssertEqual(fringe.numbers[18], 0)
    }

    func testRadialValuesAroundEachSquare() throws {
        var fringe = ChannelCorrection()
        fringe.own = (0..<20).map { i in
            let v = (0..<6).map { k in Float((i * 5 + k * 3) % 9 - 4) * 0.25 }
            return .init(blue: v[0], red: v[1], green: v[2], blueTall: v[3], redTall: v[4], greenTall: v[5])
        }
        let known: [[Float]] = [
            [0.95, 0.1, -0.6618, 0.0000, 0.6618, 0.3176, -0.0000, -0.3176],
            [-0.8, -0.5, 0.0000, -0.0000, 0.0000, 0.0588, -0.1176, 0.2353],
            [0.1, 0.5, 0.4412, -0.4412, 0.0000, 0.1765, -0.1765, 0.0000],
            [0.25, -0.36, 0.8824, 0.2206, -0.4412, -0.8188, -0.2047, 0.4094],
            [0.62, 0.05, 0.5556, -0.0000, -0.5556, 0.6000, -0.0000, -0.6000],
            [0.05, 0.02, -0.2941, -0.0735, 0.1471, 0.9418, 0.2354, -0.4709],
            [-1, 0.625, -0.5000, 1.0000, 0.2500, 0.5000, -1.0000, -0.2500],
            [1.4, -0.9, 0.2500, 1.0000, -0.5000, -0.2500, -1.0000, 0.5000],
            [0.17, 0.31, -0.3332, -0.4405, 0.3095, -0.0317, -0.0079, 0.0159],
            [-0.45, 0.003, -0.0526, -0.0364, 0.1680, -0.0000, -0.0337, 0.0337],
        ]
        for k in known {
            let got = fringe.around(x: k[0], y: k[1])
            for (value, want) in zip([got.red.x, got.green.x, got.blue.x, got.red.y, got.green.y, got.blue.y], k[2...]) {
                XCTAssertEqual(value, want, accuracy: 0.003)
            }
        }
        XCTAssertEqual(try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(fringe)), fringe)

        // Both sides of square 8 by the same amount, away from its middle; nothing in the squares beside it.
        var one = ChannelCorrection()
        one.own[7] = .init(blue: 2, red: 0, blueTall: 1)
        XCTAssertFalse(one.isOff)
        XCTAssertEqual(one.numbers[18], 1)
        XCTAssertEqual(one.blue(x: 0.17, y: -0.15625).x, 2, accuracy: 0.001)
        XCTAssertEqual(one.blue(x: -0.17, y: -0.15625).x, -2, accuracy: 0.001)
        XCTAssertEqual(one.blue(x: 0, y: -0.15625 + 0.1328).y, 1, accuracy: 0.001)
        XCTAssertEqual(one.blue(x: 0, y: -0.15625 - 0.1328).y, -1, accuracy: 0.001)
        XCTAssertEqual(one.blue(x: 0, y: -0.15625).x, 0, accuracy: 0.001)
        XCTAssertEqual(one.blue(x: 0.3, y: -0.15625).x, 0)
        XCTAssertEqual(one.blue(x: 0, y: 0.15).y, 0)
    }

    /// Four quarters were saved before; every square keeps what its place had.
    func testQuartersBecomeSquares() throws {
        let old = Data(#"{"quarters":[{"blue":1},{"blue":3},{"blue":-1,"red":2},{"blue":-3}],"quarterBlend":0.2}"#.utf8)
        let read = try JSONDecoder().decode(ChannelCorrection.self, from: old)
        XCTAssertEqual(read.rounds.map(\.blue), [1, 1, 2, 3, 3, 1, 1, 2, 3, 3, -1, -1, -2, -3, -3, -1, -1, -2, -3, -3])
        XCTAssertEqual(read.rounds[10].red, 2)
        XCTAssertEqual(read.rounds[10].redTall, 2)
        XCTAssertEqual(read.roundBlend, 0.2)
        XCTAssertEqual(try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(read)), read)
    }

    func testSidewaysAndUpAndDownAreApart() throws {
        var fringe = ChannelCorrection()
        fringe.rounds[4].blue = 3   // top right, sideways only
        fringe.rounds[4].blueTall = 0
        fringe.rounds[15].greenTall = -2   // bottom left, up and down only
        let place = fringe.blue(x: 0.8, y: -0.6)
        XCTAssertEqual(place.x, 2.4, accuracy: 0.001)
        XCTAssertEqual(place.y, 0)
        let green = fringe.green(x: -0.8, y: 0.6)
        XCTAssertEqual(green.x, 0)
        XCTAssertEqual(green.y, -1.2, accuracy: 0.001)
        XCTAssertFalse(fringe.isOff)
        XCTAssertEqual(try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(fringe)), fringe)
        // What was saved before goes both ways, as it did.
        let old = try JSONDecoder().decode(ChannelCorrection.Round.self, from: Data(#"{"blue":1.5,"red":-1,"green":0.5}"#.utf8))
        XCTAssertEqual(old.blueTall, 1.5)
        XCTAssertEqual(old.redTall, -1)
        XCTAssertEqual(old.greenTall, 0.5)
    }

    func testCirclesWeakenTowardsTheMiddle() throws {
        var fringe = ChannelCorrection()
        for (distance, share) in [(0, 0), (0.1, 0), (0.31, 0.3), (0.55, 0.5), (0.8, 1), (1.4, 1)] as [(Float, Float)] {
            XCTAssertEqual(fringe.ring(at: distance), share, accuracy: 0.0001)
        }
        var last: Float = -1
        for step in 0...100 {   // never a jump the other way
            let now = fringe.ring(at: Float(step) / 100)
            XCTAssertGreaterThanOrEqual(now, last)
            last = now
        }
        fringe.rings = [0.1, 0.2, 0.6, 0.8]
        fringe.ringBorders = [0.5, 0.3, 0.3]   // out of order must not break it
        XCTAssertEqual(fringe.ring(at: 0.1), 0.1, accuracy: 0.0001)
        XCTAssertEqual(fringe.ring(at: 1), 0.8, accuracy: 0.0001)
        XCTAssertEqual(try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(fringe)), fringe)
    }

    func testASquareKeepsItsRadialValuesToItself() throws {
        var fringe = ChannelCorrection()
        fringe.rounds[9] = .init(blue: 3)   // at the right edge, second row
        XCTAssertFalse(fringe.isOff)
        for (x, y) in [(0.59, -0.15), (0.9, 0.01), (0.9, -0.32), (-0.9, -0.15), (0, 0.5)] as [(Float, Float)] {
            XCTAssertEqual(fringe.blue(x: x, y: y).x, 0)
            XCTAssertEqual(fringe.blue(x: x, y: y).y, 0)
        }
        let inside = fringe.blue(x: 0.8, y: -0.15)
        XCTAssertEqual((inside.x * inside.x + inside.y * inside.y).squareRoot(), 3, accuracy: 0.001)
        XCTAssertGreaterThan(inside.x, 0)
        XCTAssertLessThan(inside.y, 0)
        XCTAssertEqual(fringe.red(x: 0.8, y: -0.15).x, 0)
        XCTAssertEqual(try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(fringe)), fringe)
    }

    /// The radial values of the version before stay the same in all squares.
    func testRadialValuesOfTheVersionBefore() throws {
        let side = #"{"blueInner":-0.7,"blueEdge":-1.4,"redInner":0.3,"redEdge":0.6,"middle":0.5}"#
        let old = Data(#"{"redX":0,"redY":0,"blueX":0,"blueY":0,"even":true,"sides":[\#(side),\#(side),\#(side),\#(side)]}"#.utf8)
        let read = try JSONDecoder().decode(ChannelCorrection.self, from: old)
        XCTAssertEqual(read.rounds, [ChannelCorrection.Round](repeating: .init(blue: -1.4, red: 0.6), count: 20))
        XCTAssertTrue(read.sides.allSatisfy(\.isOff))
        XCTAssertEqual(read.blue(x: 1, y: 0).x, -1.4, accuracy: 0.001)
    }

    func testBrightColoursGetMore() {
        var fringe = ChannelCorrection()
        XCTAssertEqual(fringe.share(brightness: 0), 0)
        XCTAssertEqual(fringe.share(brightness: 1), 1)
        XCTAssertLessThan(fringe.share(brightness: 0.2), fringe.share(brightness: 0.4))
        fringe.onDark = 0.3
        XCTAssertEqual(fringe.share(brightness: 0), 0.3, accuracy: 0.001)
    }

    func testOldSettingsStillOpen() throws {
        let old = Data(#"{"redX":0,"redY":0,"blueX":0,"blueY":0,"redRadial":0.4,"blueRadial":-2,"redInner":1,"blueInner":-1,"top":1}"#.utf8)
        let read = try JSONDecoder().decode(ChannelCorrection.self, from: old)
        XCTAssertTrue(read[.top].isOff)
        XCTAssertEqual(read[.left].blueEdge, -2)
        XCTAssertEqual(read[.left].blueInner, -0.5)
        XCTAssertEqual(read[.bottom].blueEdge, -1.75, accuracy: 0.001)
        XCTAssertEqual(try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(read)), read)
    }
}
