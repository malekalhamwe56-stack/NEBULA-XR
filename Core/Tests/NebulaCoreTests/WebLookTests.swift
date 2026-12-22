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

final class WebSVGTests: XCTestCase {
    func testNeutralHasNoPrimitives() {
        XCTAssertTrue(WebLook.svg(ColorAdjustments(), grade: nil).isEmpty)
        XCTAssertTrue(WebLook.svg(ColorAdjustments(), grade: ColorGrade()).isEmpty)
    }

    func testCoolingMakesBlueTableHigher() {
        var a = ColorAdjustments()
        a[.temperature] = -1
        let tables = WebLook.svg(a, grade: nil)
        XCTAssertEqual(tables.first?.tag, "feComponentTransfer")
        let mid = WebLook.tone(0.5, a, nil)
        XCTAssertGreaterThan(mid.z, mid.x)
    }

    func testSharpnessAndSaturation() {
        var a = ColorAdjustments()
        a[.sharpness] = 1
        a[.saturation] = 1.5
        XCTAssertEqual(WebLook.svg(a, grade: nil).map(\.tag), ["feColorMatrix", "feConvolveMatrix"])
    }

    func testCurvesReachTheTables() {
        var grade = ColorGrade()
        grade.curves[0][2] = 0.7
        XCTAssertGreaterThan(WebLook.tone(0.5, ColorAdjustments(), grade).y, 0.6)
    }
}
