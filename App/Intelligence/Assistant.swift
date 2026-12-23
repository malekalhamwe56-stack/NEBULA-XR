import Combine
import Foundation
import FoundationModels
import NebulaCore

struct ChatLine: Identifiable {
    let id = UUID()
    let fromUser: Bool
    /// Free text, or a localisation key when `localised` is true.
    let text: String
    var localised = false
}

/// Runs spoken or typed requests. Commands work offline; open questions use Apple's
/// on-device model when the iPhone offers it.
@MainActor
final class Assistant: ObservableObject {
    static let shared = Assistant()

    @Published private(set) var lines: [ChatLine] = []
    @Published private(set) var thinking = false

    func submit(_ input: String) async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        lines.append(ChatLine(fromUser: true, text: text))
        if let command = CommandParser.parse(text), text.split(separator: " ").count <= 8 {
            run(command)
            return
        }
        await answer(text)
    }

    private func say(_ key: String) { lines.append(ChatLine(fromUser: false, text: key, localised: true)) }

    private func run(_ command: AssistantCommand) {
        let model = AppModel.shared
        let player = PlayerEngine.shared
        switch command {
        case .play:
            if !player.isPlaying { player.togglePlay() }
        case .pause:
            if player.isPlaying { player.togglePlay() }
        case .skip(let seconds):
            player.seek(to: player.time + Double(seconds))
        case .brighter:
            model.adjustments[.brightness] = model.adjustments[.brightness] + 0.15
        case .darker:
            model.adjustments[.brightness] = model.adjustments[.brightness] - 0.15
        case .biggerScreen:
            model.screen.size = min(model.screen.size + 0.15, 1)
        case .smallerScreen:
            model.screen.size = max(model.screen.size - 0.15, 0.3)
        case .enhancement(let on):
            model.enhancementOn = on
        case .subtitles(let on):
            SubtitleEngine.shared.shown = on
        case .autoDirector(let on):
            SceneAnalyzer.shared.autoDirector = on
        case .profile(let id):
            if let profile = model.profiles.profile(id: "builtin." + id) { model.apply(profile) }
        case .openService(let id):
            if let service = StreamingService.builtIn.first(where: { $0.id == id }) {
                BrowserModel.shared.open(service.url, inNewTab: true)
                model.tab = .home
                if DisplayCoordinator.shared.info != nil { DisplayCoordinator.shared.showWeb = true }
            }
        case .movieMode:
            model.startMovieExperience()
        case .resetPicture:
            model.adjustments = ColorAdjustments()
            model.grade = ColorGrade()
        }
        say("Done")
    }

    private func answer(_ question: String) async {
        guard case .available = SystemLanguageModel.default.availability else {
            say("I can follow commands. Open questions need Apple Intelligence, which is not available on this iPhone or language.")
            return
        }
        thinking = true
        defer { thinking = false }
        var instructions = "You are the assistant inside a video viewing app. Answer briefly. "
            + "If you do not know something about the video, say so; never invent plot details."
        if let video = PlayerEngine.shared.video {
            instructions += " The open video is titled \"\(video.title)\"."
            // Only what has been heard up to now, so there are no spoilers.
            let time = PlayerEngine.shared.time
            let heard = SubtitleEngine.shared.cues.filter { $0.start <= time }.map(\.text).joined(separator: " ")
            if !heard.isEmpty { instructions += " Dialogue so far: " + String(heard.suffix(5000)) }
        }
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: question)
            lines.append(ChatLine(fromUser: false, text: response.content))
        } catch {
            say("The on-device model could not answer that")
        }
    }
}
