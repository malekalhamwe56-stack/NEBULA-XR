import Foundation

/// What a typed or spoken request asks for. Works offline in Arabic and English.
public enum AssistantCommand: Equatable, Sendable {
    case play, pause
    case skip(Int)
    case brighter, darker
    case biggerScreen, smallerScreen
    case enhancement(Bool)
    case subtitles(Bool)
    case autoDirector(Bool)
    case profile(String)     // built-in profile id
    case openService(String) // streaming service id
    case movieMode
    case resetPicture
}

public enum CommandParser {
    /// Folds Arabic spelling variants and case so matching is forgiving.
    public static func normalise(_ input: String) -> String {
        var text = input.lowercased()
        for (from, to) in [("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ى", "ي"), ("ة", "ه"), ("ـ", "")] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        text = String(text.unicodeScalars.filter { !(0x064B...0x0652).contains($0.value) }.map(Character.init))
        return text
    }

    private static func has(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains(normalise($0)) }
    }

    private static func number(in text: String) -> Int? {
        let digits = text.map { c -> Character in
            if let v = c.wholeNumberValue { return Character(String(v)) }
            return " "
        }
        return String(digits).split(separator: " ").first.flatMap { Int($0) }
    }

    public static func parse(_ input: String) -> AssistantCommand? {
        let t = normalise(input)
        if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        let off = has(t, ["off", "disable", "stop", "hide", "اطفي", "اوقف", "الغي", "شيل", "بدون"])

        if has(t, ["youtube", "يوتيوب"]) { return .openService("youtube") }
        if has(t, ["netflix", "نتفلكس", "نتفليكس"]) { return .openService("netflix") }
        if has(t, ["disney", "ديزني"]) { return .openService("disney") }
        if has(t, ["prime", "برايم"]) { return .openService("prime") }
        if has(t, ["subtitle", "caption", "ترجمه"]) { return .subtitles(!off) }
        if has(t, ["director", "المخرج"]) { return .autoDirector(!off) }
        if has(t, ["enhance", "تحسين"]) { return .enhancement(!off) }
        if has(t, ["movie mode", "cinema mode", "وضع السينما", "وضع الفيلم"]) { return .movieMode }
        if has(t, ["reset", "اعاده ضبط", "رجع الاعدادات", "افتراضي"]) { return .resetPicture }

        let amount = number(in: t) ?? 10
        if has(t, ["back", "rewind", "ارجع", "رجع", "للخلف", "ورا"]) { return .skip(-amount) }
        if has(t, ["forward", "skip", "قدم", "للامام", "لقدام"]) { return .skip(amount) }

        if has(t, ["brighter", "brighten", "افتح الصوره", "سطوع", "فتح الصوره", "نور"]) {
            return has(t, ["less", "lower", "down", "قلل", "خفف", "وطي"]) ? .darker : .brighter
        }
        if has(t, ["darker", "dim", "عتم", "غمق", "اغمق"]) { return .darker }
        if has(t, ["bigger", "larger", "كبر", "اكبر"]) { return .biggerScreen }
        if has(t, ["smaller", "صغر", "اصغر"]) { return .smallerScreen }

        let profiles: [(String, [String])] = [
            ("imax", ["imax", "ايماكس"]), ("night", ["night", "ليلي", "الليل"]), ("gaming", ["gaming", "game", "العاب"]),
            ("anime", ["anime", "انمي", "كرتون"]), ("vivid", ["vivid", "زاهي"]), ("warm", ["warm", "دافي"]),
            ("black", ["oled", "black", "سواد"]), ("documentary", ["documentary", "وثائقي"]),
            ("film", ["film look", "مظهر الفيلم"]), ("natural", ["natural", "طبيعي"]), ("cinema", ["cinema", "سينما"])
        ]
        for (id, words) in profiles where has(t, words) { return .profile(id) }

        if has(t, ["pause", "stop", "وقف", "اوقف"]) { return .pause }
        if has(t, ["play", "resume", "شغل", "كمل", "تابع"]) { return .play }
        return nil
    }
}
