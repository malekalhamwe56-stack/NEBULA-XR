import AVKit
import NebulaCore
import SwiftUI

/// Keeps a cinema film on the glasses while the person uses another app.
///
/// iPhone apps cannot draw in the background, so the film is handed to iOS: our own window and scene leave
/// the display, and AVPlayer's external playback takes it full screen. That needs both an
/// AVPlayerViewController on the iPhone and usesExternalPlaybackWhileExternalScreenIsActive. When iOS does
/// not take over, the film may float in picture in picture, which iOS mirrors to the glasses.
@MainActor
final class AwayMode: ObservableObject {
    static let shared = AwayMode()

    enum State { case off, starting, active, refused }

    /// What was measured a moment after the person last left the app.
    enum Result: String {
        case stayed = "Last time: the film stayed on the glasses"
        case floated = "Last time: the film floated in a small window"
        case soundOnly = "Last time: only the sound went on"
        case stopped = "Last time: the film stopped"
    }

    @Published private(set) var state = State.off
    @Published private(set) var lastResult: Result?
    fileprivate(set) var floating = false
    /// Started by leaving the app, so it ends by itself on return.
    private var automatic = false
    private var watch: NSKeyValueObservation?
    private var player: AVPlayer { PlayerEngine.shared.player }

    var isOn: Bool { state != .off }

    /// Picture in picture would pull the film off the glasses, so it may start only when iOS did not take over.
    var mayFloat: Bool { AppModel.shared.keepFilm && state != .active && state != .starting || state == .refused }

    private init() {
        lastResult = UserDefaults.standard.string(forKey: "awayResult").flatMap(Result.init)
    }

    func start() {
        watch = player.observe(\.isExternalPlaybackActive) { [weak self] player, _ in
            let active = player.isExternalPlaybackActive
            Task { @MainActor in self?.externalPlayback(active) }
        }
        let centre = NotificationCenter.default
        func on(_ name: Notification.Name, _ work: @escaping @MainActor () -> Void) {
            centre.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { work() } }
        }
        on(UIApplication.willResignActiveNotification) { AwayMode.shared.leaving() }
        on(UIApplication.didEnterBackgroundNotification) { AwayMode.shared.measure() }
        on(UIApplication.didBecomeActiveNotification) { AwayMode.shared.returned() }
    }

    /// Hands the film to iOS. Done before leaving, the person can see that it worked.
    func begin(automatic: Bool = false) {
        guard state == .off, PlayerEngine.shared.video != nil, DisplayCoordinator.shared.info != nil else { return }
        self.automatic = automatic
        state = .starting
        PlayerEngine.shared.prepareForAway(true)
        player.allowsExternalPlayback = true
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        try? AVAudioSession.sharedInstance().setActive(true)
        DisplayCoordinator.shared.refresh()
        MainViewController.glassesScene(enabled: false)
        if player.isExternalPlaybackActive { state = .active }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self, self.state == .starting else { return }
            self.state = .refused
        }
    }

    func end() {
        guard state != .off else { return }
        state = .off
        automatic = false
        player.usesExternalPlaybackWhileExternalScreenIsActive = false
        player.audiovisualBackgroundPlaybackPolicy = .automatic
        MainViewController.glassesScene(enabled: true)
        PlayerEngine.shared.prepareForAway(false)
        DisplayCoordinator.shared.awayEnded()
    }

    private func externalPlayback(_ active: Bool) {
        guard isOn else { return }
        if active { state = .active } else if state == .active { state = .refused }
    }

    private func leaving() {
        let content = DisplayCoordinator.shared.content
        guard AppModel.shared.keepFilm, state == .off, PlayerEngine.shared.isPlaying,
              content == .enhanced || content == .system else { return }
        begin(automatic: true)
    }

    private func measure() {
        guard isOn else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard let self, UIApplication.shared.applicationState == .background else { return }
            let playing = self.player.timeControlStatus != .paused
            let result: Result = !playing ? .stopped : self.player.isExternalPlaybackActive ? .stayed
                : self.floating ? .floated : .soundOnly
            self.lastResult = result
            UserDefaults.standard.set(result.rawValue, forKey: "awayResult")
        }
    }

    private func returned() {
        if automatic { end() }
    }
}

/// Apple's own player on the iPhone. iOS only takes a film to the display from here.
struct HandoverPlayer: UIViewControllerRepresentable {
    @ObservedObject private var away = AwayMode.shared
    @ObservedObject private var model = AppModel.shared

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = PlayerEngine.shared.player
        controller.showsPlaybackControls = false
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.allowsPictureInPicturePlayback = away.mayFloat
        controller.canStartPictureInPictureAutomaticallyFromInline = away.mayFloat
    }

    @MainActor
    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        func playerViewControllerDidStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
            AwayMode.shared.floating = true
        }

        func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
            AwayMode.shared.floating = false
        }

        func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(
            _ playerViewController: AVPlayerViewController) -> Bool { false }
    }
}

struct AwayButton: View {
    @ObservedObject private var away = AwayMode.shared

    var body: some View {
        Button(away.isOn ? "Back to NEBULA's picture" : "Get ready to leave the app") {
            away.isOn ? away.end() : away.begin()
        }
    }
}

/// The film on the glasses, on the iPhone's home screen: a small picture and the way out of the app.
struct FilmPanel: View {
    @ObservedObject private var away = AwayMode.shared
    @ObservedObject private var player = PlayerEngine.shared

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                HandoverPlayer()
                    .frame(width: 160, height: 90)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: player.video?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                    status.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if away.isOn { TransportControls() }
            Button { away.isOn ? away.end() : away.begin() } label: {
                Label(away.isOn ? "Back to NEBULA's picture" : "Get ready to leave the app",
                      systemImage: away.isOn ? "arrow.uturn.backward" : "rectangle.portrait.and.arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var status: some View {
        switch away.state {
        case .off:
            if let result = away.lastResult { Text(L(result.rawValue)) } else { Text("On the glasses with NEBULA's picture") }
        case .starting: Text("Handing the film to iOS…")
        case .active: Text("Ready: iOS is showing the film. You can open other apps now.")
        case .refused: Text("iOS did not take the film. It will float in a small window when you leave.")
        }
    }
}
