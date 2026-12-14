import Foundation

public struct SubtitleCue: Codable, Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var text: String
    public var translation: String?

    public init(start: Double, end: Double, text: String, translation: String? = nil) {
        self.start = start
        self.end = end
        self.text = text
        self.translation = translation
    }
}

public struct TimedWord: Equatable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

public enum Subtitles {
    /// The cue on screen at a time. Cues must be sorted by start.
    public static func cue(at time: Double, in cues: [SubtitleCue]) -> SubtitleCue? {
        var low = 0, high = cues.count
        while low < high {
            let middle = (low + high) / 2
            if cues[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        guard low > 0, time < cues[low - 1].end else { return nil }
        return cues[low - 1]
    }

    /// Groups recognised words into readable lines.
    public static func cues(from words: [TimedWord], maxCharacters: Int = 70,
                            maxDuration: Double = 5, maxGap: Double = 0.9) -> [SubtitleCue] {
        var result: [SubtitleCue] = []
        var line = "", start = 0.0, end = 0.0
        func flush() {
            let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { result.append(SubtitleCue(start: start, end: max(end, start + 0.8), text: text)) }
            line = ""
        }
        for word in words {
            let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            if !line.isEmpty && (line.count + text.count + 1 > maxCharacters
                                 || word.end - start > maxDuration || word.start - end > maxGap) {
                flush()
            }
            if line.isEmpty { start = word.start }
            line += line.isEmpty ? text : " " + text
            end = word.end
            if let last = text.last, ".?!؟。".contains(last) { flush() }
        }
        flush()
        // A short line must not run into the next one.
        for i in 0..<max(result.count - 1, 0) {
            result[i].end = min(result[i].end, max(result[i + 1].start, result[i].start + 0.1))
        }
        return result
    }

    private static func seconds(_ stamp: Substring) -> Double? {
        let parts = stamp.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            .split(separator: ":")
        guard parts.count == 3 || parts.count == 2 else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part), value >= 0 else { return nil }
            total = total * 60 + value
        }
        return total
    }

    /// Reads SubRip (.srt) and simple WebVTT files.
    public static func parse(_ text: String) -> [SubtitleCue] {
        let lines = text.replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var cues: [SubtitleCue] = []
        var i = 0
        while i < lines.count {
            let parts = lines[i].components(separatedBy: "-->")
            i += 1
            guard parts.count == 2, let start = seconds(Substring(parts[0])),
                  let end = seconds(parts[1].trimmingCharacters(in: .whitespaces).split(separator: " ").first ?? "")
            else { continue }
            var body: [String] = []
            while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty,
                  !lines[i].contains("-->") {
                body.append(lines[i].replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
                i += 1
            }
            if !body.isEmpty, end > start {
                cues.append(SubtitleCue(start: start, end: end, text: body.joined(separator: "\n")))
            }
        }
        return cues.sorted { $0.start < $1.start }
    }

    public static func srt(_ cues: [SubtitleCue], translated: Bool) -> String {
        func stamp(_ time: Double) -> String {
            let ms = Int((max(time, 0) * 1000).rounded())
            return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, ms % 1000)
        }
        return cues.enumerated().map { index, cue in
            let text = translated ? (cue.translation ?? cue.text) : cue.text
            return "\(index + 1)\n\(stamp(cue.start)) --> \(stamp(cue.end))\n\(text)\n"
        }.joined(separator: "\n")
    }
}
