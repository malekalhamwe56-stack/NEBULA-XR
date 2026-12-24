import Foundation

public struct WebApp: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var url: URL
    public var symbol: String
    /// Tile colour, 0xRRGGBB.
    public var colour: UInt32

    public init(id: String, name: String, url: URL, symbol: String, colour: UInt32) {
        self.id = id
        self.name = name
        self.url = url
        self.symbol = symbol
        self.colour = colour
    }

    /// An app the person added. It has no symbol: its first letter or the site's own icon is shown.
    public init(name: String, url: URL) {
        let host = (url.host ?? "").replacingOccurrences(of: "www.", with: "")
        let shown = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let palette: [UInt32] = [0x2F7FB8, 0x1F8F5F, 0x6F4BB5, 0xB5603F, 0x167A6B, 0xA8386B, 0x4B57B8, 0x8A6A2F]
        let index = host.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xFFFF } % palette.count
        self.init(id: "own-" + UUID().uuidString, name: shown.isEmpty ? host : shown, url: url, symbol: "", colour: palette[index])
    }

    public var isOwn: Bool { id.hasPrefix("own-") }

    /// Where many sites keep their icon; asked from the site itself and nobody else.
    public var icon: URL? {
        guard isOwn, let host = url.host else { return nil }
        return URL(string: "https://\(host)/apple-touch-icon.png")
    }

    private static func app(_ id: String, _ name: String, _ address: String, _ symbol: String, _ colour: UInt32) -> WebApp {
        WebApp(id: id, name: name, url: URL(string: address)!, symbol: symbol, colour: colour)
    }

    public static let builtIn: [WebApp] = [
        app("youtube", "YouTube", "https://www.youtube.com", "play.rectangle.fill", 0xC4302B),
        app("whatsapp", "WhatsApp", "https://web.whatsapp.com", "phone.bubble.fill", 0x1F8F5F),
        app("telegram", "Telegram", "https://web.telegram.org", "paperplane.fill", 0x2F7FB8),
        app("instagram", "Instagram", "https://www.instagram.com", "camera.fill", 0xA8386B),
        app("tiktok", "TikTok", "https://www.tiktok.com", "music.note", 0x2A2D35),
        app("x", "X", "https://x.com", "at", 0x3A3F4A),
        app("facebook", "Facebook", "https://www.facebook.com", "person.2.fill", 0x35589A),
        app("netflix", "Netflix", "https://www.netflix.com", "film.fill", 0x8E1B22),
        app("primevideo", "Prime Video", "https://www.primevideo.com", "play.circle.fill", 0x1A6FA8),
        app("shahid", "Shahid", "https://shahid.mbc.net", "tv.fill", 0x167A6B),
        app("twitch", "Twitch", "https://www.twitch.tv", "gamecontroller.fill", 0x6F4BB5),
        app("spotify", "Spotify", "https://open.spotify.com", "waveform", 0x237A45),
        app("discord", "Discord", "https://discord.com/app", "headphones", 0x4B57B8),
        app("claude", "Claude", "https://claude.ai", "sparkles", 0xB5603F),
        app("gmail", "Gmail", "https://mail.google.com", "envelope.fill", 0xA84A3D),
        app("search", "Search", "https://duckduckgo.com", "magnifyingglass", 0x4A5260)
    ]
}
