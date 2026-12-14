import CoreGraphics
import XCTest
@testable import NebulaCore

final class AdjustmentTests: XCTestCase {
    func testDefaultsAreNeutral() {
        XCTAssertTrue(ColorAdjustments().isNeutral)
    }

    func testValuesAreClampedAndNonFiniteRejected() {
        var value = ColorAdjustments()
        value[.exposure] = 99
        XCTAssertEqual(value.exposure, 2)
        value[.gamma] = .nan
        XCTAssertEqual(value.gamma, 1)
    }

    func testResetOneParameterKeepsOthers() {
        var value = ColorAdjustments([.tint: 0.5, .hue: 30])
        value.reset(.tint)
        XCTAssertEqual(value.tint, 0)
        XCTAssertEqual(value.hue, 30)
    }

    func testDecodingFillsMissingAndClampsBadValues() throws {
        let data = Data(#"{"contrast": 40}"#.utf8)
        let value = try JSONDecoder().decode(ColorAdjustments.self, from: data)
        XCTAssertEqual(value.contrast, 0.5)
        XCTAssertEqual(value.saturation, 1)
    }
}

final class ProfileTests: XCTestCase {
    func testExportImportRoundTrip() throws {
        var library = ProfileLibrary()
        let made = library.add(name: "  Mine  ", adjustments: ColorAdjustments([.shadows: 0.4]))
        let data = try library.export(id: made.id)
        let copy = try library.importProfile(data)
        XCTAssertEqual(copy.name, "Mine")
        XCTAssertEqual(copy.adjustments, made.adjustments)
        XCTAssertNotEqual(copy.id, made.id)
    }

    func testBuiltInProfilesAreReadOnly() {
        var library = ProfileLibrary()
        XCTAssertFalse(library.update(id: "builtin.cinema", adjustments: ColorAdjustments()))
        XCTAssertNotNil(library.duplicate(id: "builtin.cinema"))
        XCTAssertEqual(library.custom.count, 1)
    }

    func testRejectsOtherFiles() {
        var library = ProfileLibrary()
        XCTAssertThrowsError(try library.importProfile(Data("{}".utf8)))
        XCTAssertThrowsError(try library.importProfile(Data(count: 100_000)))
    }
}

final class GeometryTests: XCTestCase {
    func testWideVideoIsLetterboxed() {
        let layout = ScreenGeometry.layout(content: CGSize(width: 1920, height: 800),
                                           surface: CGSize(width: 1920, height: 1200),
                                           settings: ScreenSettings())
        XCTAssertEqual(layout.picture.width, 1920, accuracy: 0.5)
        XCTAssertEqual(layout.picture.height, 800, accuracy: 0.5)
        XCTAssertEqual(layout.picture.minY, 200, accuracy: 0.5)
    }

    func testFillCoversTheWholeSurface() {
        var settings = ScreenSettings()
        settings.fill = true
        let layout = ScreenGeometry.layout(content: CGSize(width: 1920, height: 800),
                                           surface: CGSize(width: 1920, height: 1200), settings: settings)
        XCTAssertEqual(layout.screen.height, 1200, accuracy: 0.5)
        XCTAssertEqual(layout.picture.width, 2880, accuracy: 0.5)
    }

    func testSizeAndOffset() {
        var settings = ScreenSettings()
        settings.size = 0.5
        settings.offsetX = 0.25
        let layout = ScreenGeometry.layout(content: CGSize(width: 16, height: 10),
                                           surface: CGSize(width: 1600, height: 1000), settings: settings)
        XCTAssertEqual(layout.screen.width, 800, accuracy: 0.5)
        XCTAssertEqual(layout.screen.midX, 1200, accuracy: 0.5)
    }

    func testQuarterTurns() {
        XCTAssertEqual(VideoOrientation.quarterTurns(a: 1, b: 0), 0)
        XCTAssertEqual(VideoOrientation.quarterTurns(a: 0, b: 1), 1)
        XCTAssertEqual(VideoOrientation.quarterTurns(a: -1, b: 0), 2)
        XCTAssertEqual(VideoOrientation.quarterTurns(a: 0, b: -1), 3)
    }

    func testStereoEyeShape() {
        let full = StereoFormat.sideBySide.eyeSize(frame: CGSize(width: 3840, height: 1080))
        XCTAssertEqual(full.width, 1920)
        let half = StereoFormat.sideBySide.eyeSize(frame: CGSize(width: 1920, height: 1080))
        XCTAssertEqual(half.width, 1920)
    }

    func testPaneFramesStayInsideArea() {
        let area = CGRect(x: 10, y: 20, width: 900, height: 600)
        for layout in PaneLayout.allCases {
            let frames = layout.frames(in: area)
            XCTAssertEqual(frames.count, layout.count)
            XCTAssertTrue(frames.allSatisfy { area.insetBy(dx: -0.01, dy: -0.01).contains($0) })
        }
    }
}

final class BrowserTests: XCTestCase {
    func testAddresses() {
        XCTAssertEqual(AddressResolver.resolve("youtube.com")?.absoluteString, "https://youtube.com")
        XCTAssertEqual(AddressResolver.resolve("http://example.com/a")?.absoluteString, "https://example.com/a")
        XCTAssertEqual(AddressResolver.resolve("two words")?.host, "duckduckgo.com")
        XCTAssertEqual(AddressResolver.resolve("javascript:alert(1)")?.host, "duckduckgo.com")
        XCTAssertNil(AddressResolver.resolve("file:///etc/passwd"))
        XCTAssertNil(AddressResolver.resolve("   "))
    }

    func testServiceMatchingIsNotFooledByLookalikes() {
        let netflix = StreamingService.builtIn.first { $0.id == "netflix" }!
        XCTAssertTrue(netflix.matches(URL(string: "https://www.netflix.com/browse")))
        XCTAssertFalse(netflix.matches(URL(string: "https://netflix.com.example.org")))
        XCTAssertFalse(netflix.matches(URL(string: "https://notnetflix.com")))
    }

    func testClosingLastTabLeavesAnEmptyOne() {
        var state = BrowserState()
        state.close(state.selectedID)
        XCTAssertEqual(state.tabs.count, 1)
    }

    func testTabLimit() {
        var state = BrowserState()
        for _ in 0..<30 { state.newTab() }
        XCTAssertEqual(state.tabs.count, BrowserState.maximumTabs)
    }

    func testWorkspaceRoundTripAndSessionRestore() throws {
        var state = BrowserState()
        state.update(tab: state.selectedID, url: URL(string: "https://a.example"), title: "A")
        state.newTab(url: URL(string: "https://b.example"))
        state.layout = .columns
        XCTAssertTrue(state.saveWorkspace(name: "Movie night"))
        state.newTab(url: URL(string: "https://c.example"))
        state.layout = .single
        state.openWorkspace(state.workspaces[0].id)
        XCTAssertEqual(state.tabs.count, 2)
        XCTAssertEqual(state.layout, .columns)
        let restored = try JSONDecoder().decode(BrowserState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored, state)
    }

    func testSelectedTabIsAlwaysOnAPane() {
        var state = BrowserState()
        for _ in 0..<5 { state.newTab() }
        state.layout = .columns
        XCTAssertTrue(state.paneTabs().contains { $0.id == state.selectedID })
    }

    func testHistoryDeduplicatesAndRecentServices() {
        var state = BrowserState()
        let url = URL(string: "https://m.youtube.com/")!
        state.recordVisit(url: url, title: "one")
        state.recordVisit(url: url, title: "two")
        XCTAssertEqual(state.history.count, 1)
        XCTAssertEqual(state.recentServices().map(\.id), ["youtube"])
    }
}

final class PerformanceTests: XCTestCase {
    func testSlowFramesShedWorkAndHeatCapsIt() {
        var governor = PerformanceGovernor()
        for _ in 0..<30 { governor.update(gpuMilliseconds: 9, budgetMilliseconds: 8.3, thermal: .nominal, lowPower: false) }
        XCTAssertEqual(governor.tier, .reduced)
        governor.update(gpuMilliseconds: 1, budgetMilliseconds: 8.3, thermal: .critical, lowPower: false)
        XCTAssertEqual(governor.tier, .minimal)
    }

    func testTierKeepsColourButDropsFilters() {
        let value = ColorAdjustments([.saturation: 1.4, .sharpness: 0.5, .denoise: 0.5])
        let result = QualityTier.minimal.apply(to: value)
        XCTAssertEqual(result.saturation, 1.4)
        XCTAssertEqual(result.sharpness, 0)
        XCTAssertEqual(result.denoise, 0)
    }
}

final class LibraryAndCatalogTests: XCTestCase {
    func testPositionResetsNearTheEnd() {
        var index = LibraryIndex()
        let video = index.add(fileName: "a.mp4", title: "A")
        index.savePosition(video.id, position: 50, duration: 100)
        XCTAssertEqual(index.lastPlayed?.position, 50)
        index.savePosition(video.id, position: 95, duration: 100)
        XCTAssertEqual(index.video(video.id)?.position, 0)
    }

    func testCatalogHasAll49Features() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("App/Resources/features.json"))
        let features = try FeatureCatalog.decode(data)
        XCTAssertEqual(features.map(\.id), Array(1...49))
    }
}
