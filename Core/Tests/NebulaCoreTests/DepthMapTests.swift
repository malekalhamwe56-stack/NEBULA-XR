import XCTest
@testable import NebulaCore

final class DepthMapTests: XCTestCase {
    private func step() -> DepthMap {
        let w = 259, h = 196
        return DepthMap(values: (0..<w * h).map { (100..<160).contains($0 % w) ? 255 : 0 }, width: w, height: h)
    }

    func testNeighboursNeverPassEachOther() {
        let map = step().smoothed()
        var steepest = 0
        for y in 0..<map.height {
            for x in 1..<map.width {
                steepest = max(steepest, abs(Int(map.values[y * map.width + x]) - Int(map.values[y * map.width + x - 1])))
            }
        }
        // The largest shift is 0.025 of the width per unit of depth; from 1 on the picture would tear.
        XCTAssertLessThan(Double(steepest) / 255 * Double(map.width) * 0.025, 0.6)
        XCTAssertEqual(map.values[50 * map.width + 130], 255)
        XCTAssertEqual(map.values[50 * map.width + 10], 0)
    }

    func testCutStartsAfresh() {
        let dark = DepthMap(values: [0, 0, 0, 0], width: 2, height: 2)
        let near = DepthMap(values: [255, 255, 255, 255], width: 2, height: 2)
        XCTAssertEqual(near.following(dark), near)
        XCTAssertEqual(DepthMap(values: [10, 10, 10, 10], width: 2, height: 2).following(dark).values, [4, 4, 4, 4])
        XCTAssertEqual(near.following(nil), near)
    }
}
