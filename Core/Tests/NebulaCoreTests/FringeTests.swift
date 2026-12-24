import XCTest
@testable import NebulaCore

final class FringeTests: XCTestCase {
    /// What the owner of a Beast saw: nothing at the top, blue outwards at the sides and bottom.
    func testNothingAtTheTopAndOutwardsElsewhere() {
        var fringe = ChannelCorrection()
        fringe.blueRadial = -2
        fringe.redRadial = 1
        fringe.top = 1
        for x: Float in [-1, 0, 1] { XCTAssertEqual(fringe.blue(x: x, y: -0.625).x, 0, accuracy: 0.001) }
        XCTAssertEqual(fringe.blue(x: 0, y: -0.625).y, 0, accuracy: 0.001)
        XCTAssertGreaterThan(fringe.blue(x: -0.93, y: -0.04).x, 1.5)   // drawn further in at the left
        XCTAssertLessThan(fringe.blue(x: 0.93, y: 0.04).x, -1.5)
        XCTAssertLessThan(fringe.blue(x: 0.08, y: 0.61).y, -1.5)
        XCTAssertGreaterThan(fringe.red(x: 0.08, y: 0.61).y, 0.7)
        XCTAssertLessThan(abs(fringe.blue(x: 0, y: 0).y), 0.6)
    }

    func testInnerPartAndEdgeAreSetApart() {
        var fringe = ChannelCorrection()
        fringe.blueRadial = -2
        fringe.redRadial = 1
        fringe.blueInner = -2
        fringe.redInner = 1
        var changed = fringe
        changed.blueInner = -1
        changed.redRadial = 0.4
        // Inside: blue goes outwards, red stays. At the edge: red goes inwards, blue stays.
        XCTAssertGreaterThan(changed.blue(x: 0.35, y: 0).x, fringe.blue(x: 0.35, y: 0).x)
        XCTAssertEqual(changed.red(x: 0.35, y: 0).x, fringe.red(x: 0.35, y: 0).x)
        XCTAssertLessThan(changed.red(x: 0.95, y: 0).x, fringe.red(x: 0.95, y: 0).x)
        XCTAssertEqual(changed.blue(x: 0.95, y: 0).x, fringe.blue(x: 0.95, y: 0).x)
        XCTAssertEqual(changed.blue(x: 0, y: 0.6).y, fringe.blue(x: 0, y: 0.6).y)
    }

    func testOldSettingsStillOpen() throws {
        let old = Data(#"{"redX":0,"redY":0,"blueX":0,"blueY":0,"redRadial":1,"blueRadial":-4}"#.utf8)
        let read = try JSONDecoder().decode(ChannelCorrection.self, from: old)
        XCTAssertEqual(read.blueRadial, -4)
        XCTAssertEqual(read.blueInner, -4)
        XCTAssertEqual(read.top, 0)
        XCTAssertEqual(try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(read)), read)
    }
}
