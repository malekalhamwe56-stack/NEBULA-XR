import XCTest
@testable import NebulaCore

final class GradeTests: XCTestCase {
    private func close(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ tolerance: Float = 0.002,
                       file: StaticString = #filePath, line: UInt = #line) {
        for i in 0..<3 { XCTAssertEqual(a[i], b[i], accuracy: tolerance, file: file, line: line) }
    }

    func testNeutralGradeIsIdentity() {
        let grade = ColorGrade()
        for colour in [SIMD3<Float>(0, 0, 0), SIMD3(0.2, 0.5, 0.9), SIMD3(1, 1, 1)] {
            close(grade.apply(colour), colour)
        }
    }

    func testCurveHitsItsPointsAndStaysMonotone() {
        let y: [Float] = [0, 0.1, 0.5, 0.9, 1]
        for (x, expected) in zip(ColorGrade.inputs, y) {
            XCTAssertEqual(ColorGrade.curve(x, y), expected, accuracy: 0.001)
        }
        var last: Float = -1
        for i in 0...100 {
            let value = ColorGrade.curve(Float(i) / 100, y)
            XCTAssertGreaterThanOrEqual(value, last - 0.0001)
            last = value
        }
    }

    func testBandChangesOnlyItsHue() {
        var grade = ColorGrade()
        grade.bands[ColorGrade.HueBand.red.rawValue].saturation = -1
        let red = grade.apply(SIMD3(0.8, 0.2, 0.2))
        XCTAssertEqual(red.x, red.y, accuracy: 0.002)
        close(grade.apply(SIMD3(0.2, 0.2, 0.8)), SIMD3(0.2, 0.2, 0.8))
    }

    func testGainBrightensOneChannel() {
        var grade = ColorGrade()
        grade.wheels[ColorGrade.Wheel.gain.rawValue][0] = 0.4
        let out = grade.apply(SIMD3(0.5, 0.5, 0.5))
        XCTAssertGreaterThan(out.x, 0.55)
        XCTAssertEqual(out.y, 0.5, accuracy: 0.002)
    }

    func testCubeParsesAndSamples() throws {
        // A 2-point table that inverts the picture.
        var text = "TITLE \"invert\"\nLUT_3D_SIZE 2\n"
        for b in 0..<2 { for g in 0..<2 { for r in 0..<2 { text += "\(1 - r) \(1 - g) \(1 - b)\n" } } }
        let cube = try CubeLUT.parse(text)
        close(cube.sample(SIMD3(0.25, 0.5, 1)), SIMD3(0.75, 0.5, 0))
        XCTAssertThrowsError(try CubeLUT.parse("LUT_3D_SIZE 2\n0 0 0\n"))
        XCTAssertThrowsError(try CubeLUT.parse("0 0 0\n"))
    }

    func testBakeHasRedFastest() {
        let table = ColorGrade().bake(size: 3)
        XCTAssertEqual(table.count, 27)
        XCTAssertEqual(table[1].x, 0.5, accuracy: 0.001)
        XCTAssertEqual(table[3].y, 0.5, accuracy: 0.001)
        XCTAssertEqual(table[9].z, 0.5, accuracy: 0.001)
    }
}
