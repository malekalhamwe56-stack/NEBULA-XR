import XCTest
@testable import NebulaCore

final class CorrectionStoreTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testEveryPressIsThereAfterAFreshStart() {
        var value = ChannelCorrection()
        for index in 0..<20 {
            for _ in 0..<7 {
                value.cells[index].blueX = ((value.cells[index].blueX / 0.05).rounded() + 1) * 0.05
                value.cells[index].redY = ((value.cells[index].redY / 0.05).rounded() - 1) * 0.05
                XCTAssertTrue(CorrectionStore(folder: folder).save(value))
            }
            XCTAssertEqual(CorrectionStore(folder: folder).load(), value)
        }
        value.radialBlue = -1.35
        value.radialRed = 0.4
        XCTAssertTrue(CorrectionStore(folder: folder).save(value))
        let back = CorrectionStore(folder: folder).load()
        XCTAssertEqual(back?.radialBlue, -1.35)
        XCTAssertEqual(back?.cells, value.cells)
    }

    /// JSON has no "not a number"; one such value used to stop everything from being saved.
    func testABrokenNumberDoesNotStopTheRest() {
        var value = ChannelCorrection()
        value.cells[3].blueX = 1.5
        value.cells[4].blueX = .nan
        value.quiet = .infinity
        XCTAssertTrue(CorrectionStore(folder: folder).save(value))
        XCTAssertEqual(CorrectionStore(folder: folder).load()?.cells[3].blueX, 1.5)
        XCTAssertEqual(CorrectionStore(folder: folder).load()?.cells[4].blueX, 0)
    }

    func testADamagedFileFallsBackToTheOneBefore() throws {
        let store = CorrectionStore(folder: folder)
        var value = ChannelCorrection()
        value.cells[0].redX = 1
        store.save(value)
        let first = value
        value.cells[0].redX = 2
        store.save(value)
        try Data("{".utf8).write(to: folder.appendingPathComponent("lens-colours.json"))
        XCTAssertEqual(store.load(), first)
    }

    func testRadialGrowsFromTheMiddleToEverySide() {
        var value = ChannelCorrection()
        value.radialBlue = 2
        value.radialRed = -1
        XCTAssertFalse(value.isOff)
        for (x, y, share) in [(1, 0, 1), (-0.5, 0, 0.5), (0, 0.625, 1), (0, -0.3125, 0.5)] as [(Float, Float, Float)] {
            let blue = value.blue(x: x, y: y), red = value.red(x: x, y: y)
            XCTAssertEqual((blue.x * blue.x + blue.y * blue.y).squareRoot(), 2 * share, accuracy: 0.001)
            XCTAssertEqual((red.x * red.x + red.y * red.y).squareRoot(), share, accuracy: 0.001)
            XCTAssertGreaterThan(blue.x * x + blue.y * y, 0)   // outwards
            XCTAssertLessThan(red.x * x + red.y * y, 0)        // inwards
        }
    }
}
