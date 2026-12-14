import XCTest
@testable import NebulaCore

final class AudioEffectsTests: XCTestCase {
    private func tone(_ frequency: Double, amplitude: Float, count: Int = 48_000) -> [Float] {
        (0..<count).map { amplitude * Float(sin(2 * Double.pi * frequency * Double($0) / 48_000)) }
    }

    private func run(_ settings: AudioSettings, left: [Float], right: [Float]) -> ([Float], [Float]) {
        var processor = AudioProcessor(sampleRate: 48_000)
        processor.set(settings)
        var l = left, r = right
        l.withUnsafeMutableBufferPointer { lp in
            r.withUnsafeMutableBufferPointer { rp in
                processor.process(left: lp.baseAddress!, right: rp.baseAddress!, count: lp.count)
            }
        }
        return (l, r)
    }

    /// Level of the second half, after filters have settled.
    private func level(_ x: [Float]) -> Float {
        let tail = x[(x.count / 2)...]
        return (tail.reduce(0) { $0 + $1 * $1 } / Float(tail.count)).squareRoot()
    }

    func testNeutralSettingsLeaveAudioUntouched() {
        let signal = tone(440, amplitude: 0.5, count: 1_000)
        XCTAssertEqual(run(AudioSettings(), left: signal, right: signal).0, signal)
    }

    func testZeroWidthMakesBothSidesEqual() {
        var settings = AudioSettings()
        settings.width = 0
        let (l, r) = run(settings, left: tone(440, amplitude: 0.4), right: tone(880, amplitude: 0.4))
        XCTAssertEqual(level(zip(l, r).map { $0 - $1 }), 0, accuracy: 0.001)
    }

    func testBassBoostRaisesLowTonesOnly() {
        var settings = AudioSettings()
        settings.bass = 9
        let low = tone(60, amplitude: 0.1), high = tone(4_000, amplitude: 0.1)
        XCTAssertGreaterThan(level(run(settings, left: low, right: low).0), level(low) * 2)
        XCTAssertEqual(level(run(settings, left: high, right: high).0), level(high), accuracy: 0.005)
    }

    func testDialogueLiftsTheVoiceBand() {
        var settings = AudioSettings()
        settings.dialogue = 1
        let voice = tone(2_200, amplitude: 0.1)
        XCTAssertGreaterThan(level(run(settings, left: voice, right: voice).0), level(voice) * 2)
    }

    func testNightModeNarrowsTheRange() {
        var settings = AudioSettings()
        settings.night = 1
        let quiet = tone(440, amplitude: 0.03), loud = tone(440, amplitude: 0.8)
        let before = level(loud) / level(quiet)
        let after = level(run(settings, left: loud, right: loud).0) / level(run(settings, left: quiet, right: quiet).0)
        XCTAssertLessThan(after, before / 3)
    }

    func testOutputNeverClips() {
        var settings = AudioSettings()
        settings.bass = 12
        settings.night = 1
        let loud = tone(60, amplitude: 1)
        XCTAssertLessThanOrEqual(run(settings, left: loud, right: loud).0.map(abs).max()!, 1)
    }
}
