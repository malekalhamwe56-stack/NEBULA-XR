import Combine
import Foundation
import NebulaCore
import UIKit

/// The small status line on the glasses, and the eye rest reminder.
@MainActor
final class HeadsUp: ObservableObject {
    static let shared = HeadsUp()

    @Published private(set) var notice = ""

    private var reminder = BreakReminder()
    private var timer: Timer?
    private var noticeUntil = Date.distantPast
    private let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter
    }()

    func start() {
        guard timer == nil else { return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in HeadsUp.shared.tick() }
        }
    }

    private func tick() {
        guard UIApplication.shared.applicationState == .active else { return }
        let model = AppModel.shared
        let player = PlayerEngine.shared
        // A website on the glasses counts as watching too.
        let watching = player.isPlaying || DisplayCoordinator.shared.content == .web
        if reminder.tick(playing: watching, seconds: 1) && model.breakReminders {
            notice = String(localized: "Rest your eyes: look at something far away for 20 seconds")
            noticeUntil = Date().addingTimeInterval(20)
        }
        if !notice.isEmpty && Date() > noticeUntil { notice = "" }

        var parts: [String] = []
        if model.hud {
            parts.append(time.string(from: Date()))
            let battery = UIDevice.current.batteryLevel
            if battery >= 0 { parts.append("🔋 \(Int(battery * 100))%") }
            if player.video != nil && player.duration > 0 {
                let left = Int(max(player.duration - player.time, 0))
                parts.append(String(format: "−%d:%02d:%02d", left / 3600, (left % 3600) / 60, left % 60))
            }
            switch ProcessInfo.processInfo.thermalState {
            case .serious, .critical: parts.append("🌡")
            default: break
            }
        }
        let line = notice.isEmpty ? parts.joined(separator: "  ·  ") : notice
        DisplayCoordinator.shared.showStatus(line)
    }

    func restart() {
        reminder = BreakReminder()
        notice = ""
    }
}
