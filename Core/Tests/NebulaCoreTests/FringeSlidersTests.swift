import XCTest
@testable import NebulaCore

final class FringeSlidersTests: XCTestCase {
    private var filled: ChannelCorrection {
        var value = ChannelCorrection()
        value.slidersOn = true
        value.sliders = FringeSliders(redRadial: 2.8, blueRadial: -4)
        value.sliders.all = FringeCell(blueX: 0.3, blueY: -0.7, redX: 1.1, redY: -0.2)
        value.sliders[.top] = FringeCell(blueX: 2, blueY: -3.5, redX: 0.6, redY: 1.9)
        value.sliders[.right] = FringeCell(blueX: -4.1, blueY: 0.8, redX: 5.2, redY: -1.3)
        value.sliders[.bottom] = FringeCell(blueX: 0.9, blueY: 2.4, redX: -6, redY: 3.3)
        value.sliders[.left] = FringeCell(blueX: 6, blueY: -0.4, redX: -2.2, redY: 0.7)
        return value
    }

    /// Worked out with BeastPlay's formula. The same numbers are in shader_tests.cpp.
    func testSlidersAtKnownPlaces() {
        let known: [[Float]] = [
            [0, 0, 0.3, -0.7, 1.1, -0.2],
            [1, 0, -7.8, 0.1, 9.1, -1.5],
            [-1, 0, 10.3, -1.1, -3.9, 0.5],
            [0, -0.625, 2.3, -1.7, 1.7, -0.05],
            [0.5, 0.3125, -3.3, -0.35, 2.1, 1.675],
            [-0.25, -0.125, 3.2, -1, -0.03, 0.005],
        ]
        var value = filled.inUse
        value.offsetX = 0.2
        value.offsetY = -0.1
        for row in known {
            let blue = value.blue(x: row[0] + 0.2, y: row[1] - 0.1), red = value.red(x: row[0] + 0.2, y: row[1] - 0.1)
            let green = value.green(x: row[0] + 0.2, y: row[1] - 0.1)
            XCTAssertEqual(blue.x, row[2], accuracy: 0.001)
            XCTAssertEqual(blue.y, row[3], accuracy: 0.001)
            XCTAssertEqual(red.x, row[4], accuracy: 0.001)
            XCTAssertEqual(red.y, row[5], accuracy: 0.001)
            XCTAssertEqual(green.x, 0)
            XCTAssertEqual(green.y, 0)
        }
    }

    func testRadialValuesReachBeyondFour() throws {
        XCTAssertEqual(FringeSliders.radialRange, -12...12)
        var value = ChannelCorrection()
        value.slidersOn = true
        value.sliders = FringeSliders(redRadial: 12, blueRadial: -12)
        let back = try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(value)).inUse
        XCTAssertEqual(back.red(x: 1, y: 0).x, 12, accuracy: 0.001)
        XCTAssertEqual(back.blue(x: 1, y: 0).x, -12, accuracy: 0.001)
        XCTAssertEqual(back.red(x: 0, y: 0).x, 0, accuracy: 0.001)
        XCTAssertEqual(Array(back.cellNumbers[420..<422]), [-12, 12])
    }

    func testSlidersCountAloneWhileTheyAreOn() {
        var value = filled
        value.cells[9] = FringeCell(blueX: 3, redY: 2)
        value.radialBlue = 5
        value.own[2].red = 1
        value.redX = 4
        let used = value.inUse
        XCTAssertEqual(used.numbers.count, ChannelCorrection.numberCount)
        XCTAssertEqual(used.cellNumbers.count, ChannelCorrection.cellNumberCount)
        XCTAssertEqual(used.numbers[7], 0)
        XCTAssertEqual(used.numbers[17], 0)
        XCTAssertEqual(used.numbers[18], 0)
        XCTAssertEqual(used.numbers[19], 1)
        XCTAssertEqual(used.redX, 0)
        XCTAssertEqual(used.share(brightness: 0), 1)   // dark colours get all of it, as in BeastPlay
        XCTAssertEqual(Array(used.cellNumbers[400..<404]), [0.3, -0.7, 1.1, -0.2])
        XCTAssertEqual(Array(used.cellNumbers[408..<412]), [-4.1, 0.8, 5.2, -1.3])
        XCTAssertEqual(Array(used.cellNumbers[420..<424]), [-4, 2.8, 0, 0])

        value.slidersOn = false
        XCTAssertEqual(value.inUse, value)
        XCTAssertEqual(value.numbers[19], 0)
        XCTAssertEqual(value.numbers[7], 1)
        XCTAssertTrue(value.cellNumbers[400...].allSatisfy { $0 == 0 })
    }

    func testSlidersAtZeroNeedNoWork() {
        var value = ChannelCorrection()
        value.cells[0].blueX = 1
        value.slidersOn = true
        value.sliders = FringeSliders()
        XCTAssertTrue(value.isOff)
        XCTAssertEqual(value.numbers[19], 0)
        value.sliders[.left].redY = 0.1
        XCTAssertFalse(value.isOff)
    }

    func testOlderFilesOpenWithTheValuesOfBeastPlayTurnedOff() throws {
        let old = Data(#"{"redX":1,"redY":0,"blueX":0,"blueY":0}"#.utf8)
        let read = try JSONDecoder().decode(ChannelCorrection.self, from: old)
        XCTAssertFalse(read.slidersOn)
        XCTAssertEqual(read.sliders, .beastPlay)
        XCTAssertEqual(read.redX, 1)
        let value = filled
        XCTAssertEqual(try JSONDecoder().decode(ChannelCorrection.self, from: JSONEncoder().encode(value)), value)
    }
}
