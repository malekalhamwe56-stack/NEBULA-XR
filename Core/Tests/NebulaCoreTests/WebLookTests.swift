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
