import XCTest
@testable import NebulaCore

final class FringePointsTests: XCTestCase {
    func testOnlyTheSquaresOfTheShaderChange() {
        var mine = ChannelCorrection()
        mine.cells = (0..<20).map { FringeCell(blueX: Float($0), blueY: 1, redX: 2, redY: 3) }
        mine.radialBlue = 0.5
        let next = FringePoints.put(FringePoints.first, into: mine)
        XCTAssertEqual(next.cells[0], FringeCell(blueX: 4.5, blueY: -1.75, redX: -4, redY: 0.25))
        XCTAssertEqual(next.cells[4], FringeCell(blueX: -5.75, blueY: -2, redX: 3.5, redY: 0.75))
        XCTAssertEqual(next.cells[7], FringeCell(blueX: 0, blueY: -1.25, redX: 0, redY: 1.5))
        XCTAssertEqual(next.cells[12], next.cells[7])
        XCTAssertEqual(next.cells[19], FringeCell(blueX: -7.5, blueY: -3.75, redX: 3.25, redY: 2.25))
        for index in [1, 3, 6, 8, 11, 13, 16, 18] { XCTAssertEqual(next.cells[index], mine.cells[index]) }
        XCTAssertEqual(next.radialBlue, 0.5)
        // Each square lies where the shader has its point.
        for place in FringePoints.places {
            let x = (Float(place.square % 5) + 0.5) / 5, y = (Float(place.square / 5) + 0.5) / 4
            XCTAssertEqual(x, 0.1 + 0.4 * Float(place.point % 3), accuracy: 0.001)
            XCTAssertEqual(y, 0.1 + 0.4 * Float(place.point / 3), accuracy: 0.13)
        }
    }

    func testReadsAPastedShader() {
        let text = "//!HOOK OUTPUT\nconst vec2 R[9] = vec2[9](" + (1...9).map { "vec2(\($0).5, -.25)" }.joined(separator: ", ")
            + ");\nconst vec2 B[9] = vec2[9](" + (1...9).map { "vec2(-\($0), 2.0f)" }.joined(separator: ",") + ");"
        let points = FringePoints.parse(text)
        XCTAssertEqual(points?.count, 9)
        XCTAssertEqual(points?[8], FringeCell(blueX: -9, blueY: 2, redX: 9.5, redY: -0.25))
        XCTAssertNil(FringePoints.parse("vec2 R[9] = vec2[9](vec2(1, 2));"))
        XCTAssertNil(FringePoints.parse("hello"))
    }
}
