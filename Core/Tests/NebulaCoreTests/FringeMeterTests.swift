import XCTest
@testable import NebulaCore

final class FringeMeterTests: XCTestCase {
    private let width = 1920, height = 1080

    /// A photo of the discs through a lens that puts blue and red a little beside green.
    private func photo(turn: Double, scale: Double, spread: [FringeCell], light: Double = 200, hide: Set<Int> = []) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<width * height { for k in 0..<3 { out[i * 4 + k] = 8 } }
        for index in 0..<20 where !hide.contains(index) {
            let u = (Double(index % 5) + 0.5) * 384 - 960, v = (Double(index / 5) + 0.5) * 300 - 600
            let radius = 960 * (index == 0 ? 0.036 : index == 4 ? 0.028 : 0.021) * scale
            for (channel, dx, dy) in [(0, spread[index].blueX, spread[index].blueY), (1, 0, 0),
                                      (2, spread[index].redX, spread[index].redY)] {
                let pu = u + Double(dx), pv = v + Double(dy)
                let x = 960 + scale * (cos(turn) * pu - sin(turn) * pv), y = 540 + scale * (sin(turn) * pu + cos(turn) * pv)
                for py in max(Int(y - radius - 2), 0)...min(Int(y + radius + 2), height - 1) {
                    for px in max(Int(x - radius - 2), 0)...min(Int(x + radius + 2), width - 1) {
                        let cover = min(max(radius + 0.5 - hypot(Double(px) - x, Double(py) - y), 0), 1)
                        let at = (py * width + px) * 4 + channel
                        out[at] = max(out[at], UInt8(8 + (light - 8) * cover))
                    }
                }
            }
        }
        return out
    }

    private func read(_ photo: [UInt8]) -> FringeMeter.Reading {
        photo.withUnsafeBufferPointer {
            FringeMeter.read($0.baseAddress!, width: width, height: height, rowBytes: width * 4)
        }
    }

    private var lens: [FringeCell] {
        (0..<20).map { i in
            let x = Float(i % 5) - 2, y = Float(i / 5) - 1.5
            return FringeCell(blueX: x * 1.1 + 0.3, blueY: y * 0.8, redX: -x * 0.6, redY: -y * 0.5 + 0.2)
        }
    }

    func testFindsTheSpreadHoweverTheCameraIsHeld() throws {
        for (turn, scale) in [(0.0, 0.8), (0.2, 0.75), (-0.35, 0.6), (.pi, 0.8), (.pi + 0.1, 0.7)] {
            guard case .measured(let cells) = read(photo(turn: turn, scale: scale, spread: lens)).outcome else {
                XCTFail("not measured at \(turn)")
                continue
            }
            for (got, want) in zip(cells, lens) {
                XCTAssertEqual(got.blueX, want.blueX, accuracy: 0.12)
                XCTAssertEqual(got.blueY, want.blueY, accuracy: 0.12)
                XCTAssertEqual(got.redX, want.redX, accuracy: 0.12)
                XCTAssertEqual(got.redY, want.redY, accuracy: 0.12)
            }
        }
    }

    func testTheCorrectionTakesTheSpreadAway() {
        let fix = FringeMeter.correction(for: lens, on: [FringeCell](repeating: FringeCell(), count: 20))
        XCTAssertEqual(fix[0].blueX, 1.9, accuracy: 0.026)
        XCTAssertEqual(fix[4].redX, 1.2, accuracy: 0.026)
        let left = zip(lens, fix).map { FringeCell(blueX: $0.blueX + $1.blueX, blueY: $0.blueY + $1.blueY,
                                                   redX: $0.redX + $1.redX, redY: $0.redY + $1.redY) }
        XCTAssertLessThan(FringeMeter.size(left).blue, 0.04)
        XCTAssertLessThan(FringeMeter.size(left).red, 0.04)
    }

    func testSaysWhatIsWrong() {
        let none = [FringeCell](repeating: FringeCell(), count: 20)
        XCTAssertEqual(read([UInt8](repeating: 3, count: width * height * 4)).outcome, .dark)
        XCTAssertEqual(read(photo(turn: 0, scale: 0.8, spread: none, light: 255)).outcome, .bright)
        XCTAssertEqual(read(photo(turn: 0, scale: 0.8, spread: none, hide: [15, 16, 17, 18, 19])).outcome, .seen(15))
        // One covered disc is made up from the ones beside it.
        if case .measured(let cells) = read(photo(turn: 0, scale: 0.8, spread: lens, hide: [12])).outcome {
            XCTAssertEqual(cells[12].blueX, lens[12].blueX, accuracy: 0.15)
        } else {
            XCTFail("one missing disc must not stop it")
        }
    }

    func testMiddleIgnoresAShakyReading() {
        let good = lens, bad = lens.map { FringeCell(blueX: $0.blueX + 9, blueY: 9, redX: 9, redY: 9) }
        XCTAssertEqual(FringeMeter.middle([good, bad, good, good, good]), good)
    }
}
