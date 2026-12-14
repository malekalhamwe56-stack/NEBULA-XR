import XCTest
@testable import NebulaCore

final class SubtitleTests: XCTestCase {
    func testParsesSrtAndFindsTheCue() {
        let cues = Subtitles.parse("\u{feff}1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>Hello</i>\r\nthere\r\n\r\n2\r\n00:01:00.000 --> 00:01:02.000\r\nمرحبا\r\n")
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].text, "Hello\nthere")
        XCTAssertEqual(Subtitles.cue(at: 1.5, in: cues)?.text, "Hello\nthere")
        XCTAssertNil(Subtitles.cue(at: 30, in: cues))
        XCTAssertEqual(Subtitles.cue(at: 61, in: cues)?.text, "مرحبا")
    }

    func testExportRoundTrips() {
        let cues = [SubtitleCue(start: 3661.25, end: 3662, text: "a", translation: "ب")]
        XCTAssertEqual(Subtitles.parse(Subtitles.srt(cues, translated: false))[0].start, 3661.25, accuracy: 0.001)
        XCTAssertEqual(Subtitles.parse(Subtitles.srt(cues, translated: true))[0].text, "ب")
    }

    func testWordsBecomeLines() {
        let words = [TimedWord(text: "Hi.", start: 0, end: 0.3), TimedWord(text: "How", start: 0.4, end: 0.6),
                     TimedWord(text: "are", start: 0.6, end: 0.8), TimedWord(text: "you", start: 3, end: 3.2)]
        let cues = Subtitles.cues(from: words)
        XCTAssertEqual(cues.map(\.text), ["Hi.", "How are", "you"])
        XCTAssertLessThanOrEqual(cues[0].end, cues[1].start)
    }
}

final class CommandTests: XCTestCase {
    func testEnglishAndArabicRequests() {
        XCTAssertEqual(CommandParser.parse("pause"), .pause)
        XCTAssertEqual(CommandParser.parse("شغّل الفيديو"), .play)
        XCTAssertEqual(CommandParser.parse("ارجع ٣٠ ثانية"), .skip(-30))
        XCTAssertEqual(CommandParser.parse("skip 15 seconds"), .skip(15))
        XCTAssertEqual(CommandParser.parse("كبّر الشاشة"), .biggerScreen)
        XCTAssertEqual(CommandParser.parse("افتح يوتيوب"), .openService("youtube"))
        XCTAssertEqual(CommandParser.parse("شغل الترجمة"), .subtitles(true))
        XCTAssertEqual(CommandParser.parse("turn subtitles off"), .subtitles(false))
        XCTAssertEqual(CommandParser.parse("وضع ليلي"), .profile("night"))
        XCTAssertNil(CommandParser.parse("what is the meaning of this"))
        XCTAssertNil(CommandParser.parse("   "))
    }

    func testEveryProfileCommandExists() {
        for word in ["imax", "night", "gaming", "anime", "vivid", "warm", "oled", "documentary", "film look", "natural", "cinema"] {
            guard case .profile(let id)? = CommandParser.parse(word) else { return XCTFail(word) }
            XCTAssertTrue(BuiltInProfiles.all.contains { $0.id == "builtin." + id }, id)
        }
    }
}

final class DirectorTests: XCTestCase {
    func testClassifiesScenes() {
        XCTAssertEqual(SceneDirector.kind(of: SceneStats(luminance: 0.05, spread: 0.1)), .dark)
        XCTAssertEqual(SceneDirector.kind(of: SceneStats(luminance: 0.5, spread: 0.2, faces: 2)), .people)
        XCTAssertEqual(SceneDirector.kind(of: SceneStats(luminance: 0.5, spread: 0.2, labels: ["outdoor", "sky"])), .nature)
        XCTAssertEqual(SceneDirector.kind(of: SceneStats(luminance: 0.9, spread: 0.2)), .bright)
    }

    func testBlendApproachesTargetAndClears() {
        var current: [AdjustmentKey: Float] = [:]
        for _ in 0..<30 { current = SceneDirector.blend(current, toward: [.shadows: 0.4], amount: 0.3) }
        XCTAssertEqual(current[.shadows] ?? 0, 0.4, accuracy: 0.01)
        for _ in 0..<40 { current = SceneDirector.blend(current, toward: [:], amount: 0.3) }
        XCTAssertTrue(current.isEmpty)
    }

    func testMemorySuggestsAfterRepeats() {
        var memory = PresetMemory()
        memory.record(profile: "a", scene: .dark)
        XCTAssertNil(memory.suggestion(for: .dark))
        memory.record(profile: "a", scene: .dark)
        memory.record(profile: "a", scene: .dark)
        XCTAssertEqual(memory.suggestion(for: .dark), "a")
        XCTAssertNil(memory.suggestion(for: .bright))
    }
}
