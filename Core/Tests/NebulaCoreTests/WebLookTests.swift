import XCTest
@testable import NebulaCore

final class WebLookTests: XCTestCase {
    func testNeutralIsEmpty() {
        XCTAssertEqual(WebLook.filter(ColorAdjustments()), "")
    }

    func testSettingsBecomeFilters() {
        var a = ColorAdjustments()
        a[.exposure] = 1
        a[.contrast] = 0.2
        a[.saturation] = 1.5
        a[.temperature] = 0.5
        XCTAssertEqual(WebLook.filter(a), "brightness(2.000) contrast(1.200) saturate(1.500) sepia(0.150)")
    }

    func testCoolingIsReportedAsUnsupported() {
        var a = ColorAdjustments()
        a[.temperature] = -0.5
        a[.sharpness] = 0.3
        XCTAssertEqual(WebLook.filter(a), "")
        XCTAssertEqual(Set(WebLook.unsupported(a)), [.temperature, .sharpness])
    }
}

final class WebTableTests: XCTestCase {
    private func table(_ a: ColorAdjustments, _ grade: ColorGrade = ColorGrade()) -> Data? {
        WebLook.table(a, grade: grade, lut: nil, lutAmount: 1)
    }

    func testNeutralNeedsNoTable() {
        XCTAssertNil(table(ColorAdjustments()))
    }

    func testBlackAndWhiteStayWithContrast() throws {
        var a = ColorAdjustments()
        a[.contrast] = 0.3
        let data = try XCTUnwrap(table(a))
        XCTAssertEqual(data.count, 17 * 17 * 17 * 3)
        XCTAssertEqual(Array(data.prefix(3)), [0, 0, 0])
        XCTAssertEqual(Array(data.suffix(3)), [255, 255, 255])
    }

    func testCoolingFavoursBlue() {
        var a = ColorAdjustments()
        a[.temperature] = -1
        let c = WebLook.grade(SIMD3(repeating: 0.5), a)
        XCTAssertGreaterThan(c.z, c.x)
    }

    func testCurvesReachTheTable() {
        var grade = ColorGrade()
        grade.curves[0][2] = 0.7
        XCTAssertNotNil(table(ColorAdjustments(), grade))
    }
}

final class LensFitTests: XCTestCase {
    func testMiddleIsUntouchedAndPictureNeverFolds() {
        for edge in [LensFit.edgeRange.lowerBound, LensFit.edgeRange.upperBound] {
            for start in [LensFit.startRange.lowerBound, 0.55, LensFit.startRange.upperBound] {
                var fit = LensFit()
                fit.edge = edge
                fit.start = start
                XCTAssertEqual(fit.scale(at: start * 0.99), 1)
                var last: Float = 0
                for step in 1...115 {
                    let radius = Float(step) / 100
                    XCTAssertGreaterThan(radius * fit.scale(at: radius), last)
                    last = radius * fit.scale(at: radius)
                }
            }
        }
    }

    func testBadValuesAreRepaired() {
        var fit = LensFit()
        fit.edge = 9
        fit.start = .nan
        XCTAssertEqual(fit.repaired.edge, LensFit.edgeRange.upperBound)
        XCTAssertEqual(fit.repaired.start, 0.55)
    }
}
