import XCTest
@testable import NebulaCore

final class SpaceTests: XCTestCase {
    func testPresetsAreValidTheatres() {
        XCTAssertEqual(Set(SpaceSettings.presets.map(\.id)).count, SpaceSettings.presets.count)
        for preset in SpaceSettings.presets {
            XCTAssertTrue(preset.settings.isValid, preset.id)
            XCTAssertEqual(preset.settings.mode, .theatre)
        }
    }

    func testTurningTheUprightPhoneRightLooksRight() {
        var look = LookTracker()
        // Upright: down is -y. Turning right is a negative rate about +y.
        look.integrate(rate: (0, -1, 0), gravity: (0, -1, 0), seconds: 0.1)
        XCTAssertEqual(look.yaw, 0.1, accuracy: 1e-9)
        XCTAssertEqual(look.pitch, 0, accuracy: 1e-9)
    }

    func testTurningTheFlatPhoneRightLooksRight() {
        var look = LookTracker()
        look.integrate(rate: (0, 0, -1), gravity: (0, 0, -1), seconds: 0.1)
        XCTAssertEqual(look.yaw, 0.1, accuracy: 1e-9)
    }

    func testTippingUpAndLimits() {
        var look = LookTracker()
        for _ in 0..<100 { look.integrate(rate: (1, 0, 0), gravity: (0, -1, 0), seconds: 0.1) }
        XCTAssertEqual(look.pitch, Double.pi / 2, accuracy: 1e-9)
        look.recenter()
        look.drag(dx: 0.2, dy: -0.1)
        XCTAssertEqual(look.yaw, -0.2, accuracy: 1e-9)
        XCTAssertEqual(look.pitch, -0.1, accuracy: 1e-9)
    }
}

final class GestureTests: XCTestCase {
    private func hand(x: Double, open: Bool = true) -> HandPose {
        let reach = open ? 0.3 : 0.08
        return HandPose(wrist: (x, 0.2), tips: Array(repeating: (x, 0.2 + reach), count: 4),
                        joints: Array(repeating: (x, 0.35), count: 4))
    }

    func testHeldPalmFiresOnceUntilClosed() {
        var recognizer = HandGestureRecognizer()
        var found: [HandGesture] = []
        for step in 0..<30 {
            if let g = recognizer.update(hand(x: 0.5), time: Double(step) * 0.1) { found.append(g) }
        }
        XCTAssertEqual(found, [.playPause])
        XCTAssertNil(recognizer.update(hand(x: 0.5, open: false), time: 3.1))
        for step in 32..<45 {
            if let g = recognizer.update(hand(x: 0.5), time: Double(step) * 0.1) { found.append(g) }
        }
        XCTAssertEqual(found, [.playPause, .playPause])
    }

    func testSweepSkips() {
        var recognizer = HandGestureRecognizer()
        XCTAssertNil(recognizer.update(hand(x: 0.7), time: 0))
        XCTAssertEqual(recognizer.update(hand(x: 0.4), time: 0.3), .forward)
        _ = recognizer.update(nil, time: 1.5)
        XCTAssertNil(recognizer.update(hand(x: 0.3), time: 2))
        XCTAssertEqual(recognizer.update(hand(x: 0.6), time: 2.3), .back)
    }

    func testFistDoesNothing() {
        var recognizer = HandGestureRecognizer()
        for step in 0..<20 { XCTAssertNil(recognizer.update(hand(x: 0.5, open: false), time: Double(step) * 0.1)) }
    }
}

final class TogetherTests: XCTestCase {
    func testMessagesRoundTripAndBadOnesAreRejected() {
        let message = SyncMessage(title: "Film", playing: true, position: 12)
        XCTAssertEqual(SyncMessage.decode(message.encoded()), message)
        XCTAssertNil(SyncMessage.decode(Data("junk".utf8)))
        XCTAssertNil(SyncMessage.decode(SyncMessage(title: "x", playing: false, position: -1).encoded()))
    }

    func testOnlyLargeDriftIsCorrected() {
        let message = SyncMessage(title: "Film", playing: true, position: 100)
        XCTAssertNil(message.correction(localPosition: 100.8))
        XCTAssertEqual(message.correction(localPosition: 90), 100)
    }

    func testBreakReminder() {
        var reminder = BreakReminder(minutes: 1)
        let watched = (0..<59).filter { _ in reminder.tick(playing: true, seconds: 1) }
        XCTAssertTrue(watched.isEmpty)
        XCTAssertTrue(reminder.tick(playing: true, seconds: 1))
        for _ in 0..<59 { _ = reminder.tick(playing: true, seconds: 1) }
        for _ in 0..<31 { _ = reminder.tick(playing: false, seconds: 1) }
        XCTAssertFalse(reminder.tick(playing: true, seconds: 1))
    }
}
