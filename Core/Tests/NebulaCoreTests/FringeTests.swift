import XCTest
@testable import NebulaCore

final class FringeTests: XCTestCase {
    /// The same numbers are in shader_tests.cpp, so that the app and the shader cannot drift apart.
    func testKnownPlaces() {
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
        XCTAssertEqual(fringe.numbers.count, 26)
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
