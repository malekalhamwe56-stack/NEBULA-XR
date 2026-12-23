import Foundation

public enum MediaKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case live, movie, series
    public var id: String { rawValue }
}

public struct MediaCategory: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
}

/// A channel, a film or a series from the person's own IPTV subscription.
public struct MediaItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var kind: MediaKind
    public var name: String
    public var category: String
    public var poster: URL?
    public var rating: String?
    public var fileType: String?
    /// Set only for playlist entries. Never saved, since it can hold the password.
    public var link: URL?

    public var key: String { kind.rawValue + ":" + id }

    private enum CodingKeys: String, CodingKey { case id, kind, name, category, poster, rating, fileType }
}

public struct MediaEpisode: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var season: Int
    public var number: Int
    public var title: String
    public var fileType: String?
    public var link: URL?

    private enum CodingKeys: String, CodingKey { case id, season, number, title, fileType }
}

public struct SeriesDetail: Equatable, Sendable {
    public var plot: String
    public var episodes: [MediaEpisode]
    public var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }

    public init(plot: String, episodes: [MediaEpisode]) {
        self.plot = plot
        self.episodes = episodes
    }
}

public struct WatchEntry: Codable, Identifiable, Equatable, Sendable {
    public var item: MediaItem
    public var episode: MediaEpisode?
    public var position: Double
    public var duration: Double
    public var date: Date

    public var id: String { item.key }

    public init(item: MediaItem, episode: MediaEpisode?, position: Double, duration: Double, date: Date = Date()) {
        self.item = item
        self.episode = episode
        self.position = position
        self.duration = duration
        self.date = date
    }

    public var fraction: Double { duration > 0 ? min(max(position / duration, 0), 1) : 0 }
}

/// Sign-in details. The app keeps this in the Keychain only.
public enum IPTVAccount: Codable, Equatable, Sendable {
    case xtream(server: URL, user: String, password: String)
    case playlist(URL)

    /// True when the provider's address does not encrypt what is sent, password included.
    public var isUnencrypted: Bool {
        switch self {
        case .xtream(let server, _, _): return server.scheme != "https"
        case .playlist(let url): return url.scheme != "https"
        }
    }

    public var host: String {
        switch self {
        case .xtream(let server, _, _): return server.host ?? ""
        case .playlist(let url): return url.host ?? ""
        }
    }

    public static func address(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https", parts.host?.isEmpty == false else { return nil }
        return parts.url
    }

    public static func xtream(address input: String, user: String, password: String) -> IPTVAccount? {
        let user = user.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !password.isEmpty, let url = address(input),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        // People often paste the whole player_api.php or get.php address.
        parts.query = nil
        parts.fragment = nil
        if parts.path.hasSuffix(".php") { parts.path = (parts.path as NSString).deletingLastPathComponent }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let server = parts.url else { return nil }
        return .xtream(server: server, user: user, password: password)
    }

    /// A get.php link holds a user name and password, which give a richer catalogue than the plain list.
    public static func playlist(address input: String) -> IPTVAccount? {
        guard let url = address(input) else { return nil }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if url.lastPathComponent == "get.php",
           let user = query.first(where: { $0.name == "username" })?.value,
           let password = query.first(where: { $0.name == "password" })?.value,
           let account = xtream(address: input, user: user, password: password) {
            return account
        }
        return .playlist(url)
    }

    public func api(_ action: String? = nil, _ extra: [String: String] = [:]) -> URL? {
        guard case .xtream(let server, let user, let password) = self,
              var parts = URLComponents(url: server.appendingPathComponent("player_api.php"),
                                        resolvingAgainstBaseURL: false) else { return nil }
        var items = [URLQueryItem(name: "username", value: user), URLQueryItem(name: "password", value: password)]
        if let action { items.append(URLQueryItem(name: "action", value: action)) }
        for (name, value) in extra.sorted(by: { $0.key < $1.key }) { items.append(URLQueryItem(name: name, value: value)) }
        parts.queryItems = items
        // "+" is left as it is by URLComponents, but servers read it as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    /// Addresses to try in order. iOS cannot play .mkv, .avi or raw .ts files,
    /// so for those the provider's HLS version comes first.
    public func streams(for item: MediaItem, episode: MediaEpisode? = nil) -> [URL] {
        if let link = episode?.link ?? item.link {
            if link.pathExtension.lowercased() == "ts" {
                return [link.deletingPathExtension().appendingPathExtension("m3u8"), link]
            }
            return [link]
        }
        guard case .xtream(let server, let user, let password) = self else { return [] }
        func url(_ folder: String, _ id: String, _ type: String) -> URL {
            server.appendingPathComponent(folder).appendingPathComponent(user)
                .appendingPathComponent(password).appendingPathComponent(id + "." + type)
        }
        if item.kind == .live { return [url("live", item.id, "m3u8")] }
        let folder = item.kind == .series ? "series" : "movie"
        let id = episode?.id ?? item.id
        let type = (episode?.fileType ?? item.fileType ?? "mp4").lowercased()
        if ["mp4", "m4v", "mov", "m3u8"].contains(type) { return [url(folder, id, type), url(folder, id, "m3u8")] }
        return [url(folder, id, "m3u8"), url(folder, id, "mp4")]
    }
}

/// Reads provider replies, which mix numbers and text for the same field.
public enum XtreamParser {
    public enum Failure: Error, Equatable { case badReply, refused }

    private static func text(_ value: Any?) -> String {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func rows(_ data: Data) throws -> [[String: Any]] {
        let json = try? JSONSerialization.jsonObject(with: data)
        if let rows = json as? [[String: Any]] { return rows }
        if let table = json as? [String: [String: Any]] { return Array(table.values) }
        throw Failure.badReply
    }

    private static func image(_ value: Any?) -> URL? {
        guard let url = URL(string: text(value)), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    /// The date the subscription ends, or nil when it has none.
    public static func signIn(_ data: Data) throws -> Date? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = json["user_info"] as? [String: Any] else { throw Failure.badReply }
        guard text(info["auth"]) == "1" else { throw Failure.refused }
        let status = text(info["status"]).lowercased()
        guard status.isEmpty || status == "active" || status == "trial" else { throw Failure.refused }
        return Double(text(info["exp_date"])).map { Date(timeIntervalSince1970: $0) }
    }

    public static func categories(_ data: Data) throws -> [MediaCategory] {
        try rows(data).compactMap { row in
            let id = text(row["category_id"])
            return id.isEmpty ? nil : MediaCategory(id: id, name: text(row["category_name"]))
        }
    }

    public static func items(_ data: Data, kind: MediaKind) throws -> [MediaItem] {
        try rows(data).compactMap { row in
            let id = text(row[kind == .series ? "series_id" : "stream_id"])
            guard !id.isEmpty else { return nil }
            let rating = text(row["rating"])
            let type = text(row["container_extension"])
            return MediaItem(id: id, kind: kind, name: text(row["name"]), category: text(row["category_id"]),
                             poster: image(row[kind == .series ? "cover" : "stream_icon"]),
                             rating: (Double(rating) ?? 0) > 0 ? rating : nil,
                             fileType: type.isEmpty ? nil : type, link: nil)
        }
    }

    public static func series(_ data: Data) throws -> SeriesDetail {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.badReply }
        let info = json["info"] as? [String: Any] ?? [:]
        var groups: [[[String: Any]]] = []
        if let table = json["episodes"] as? [String: [[String: Any]]] { groups = Array(table.values) }
        if let list = json["episodes"] as? [[[String: Any]]] { groups = list }
        let episodes = groups.flatMap { $0 }.compactMap { row -> MediaEpisode? in
            let id = text(row["id"])
            guard !id.isEmpty else { return nil }
            let type = text(row["container_extension"])
            return MediaEpisode(id: id, season: Int(text(row["season"])) ?? 1, number: Int(text(row["episode_num"])) ?? 0,
                                title: text(row["title"]), fileType: type.isEmpty ? nil : type, link: nil)
        }
        return SeriesDetail(plot: text(info["plot"]), episodes: episodes.sorted { ($0.season, $0.number) < ($1.season, $1.number) })
    }
}

public struct PlaylistCatalogue: Sendable {
    public var items: [MediaItem] = []
    public var episodes: [String: [MediaEpisode]] = [:]

    public init() {}

    public func categories(_ kind: MediaKind) -> [MediaCategory] {
        var seen = Set<String>()
        return items.compactMap { item in
            guard item.kind == kind, !item.category.isEmpty, seen.insert(item.category).inserted else { return nil }
            return MediaCategory(id: item.category, name: item.category)
        }
    }

    private static func attribute(_ name: String, in line: String) -> String {
        guard let start = line.range(of: name + "=\""),
              let end = line[start.upperBound...].firstIndex(of: "\"") else { return "" }
        return String(line[start.upperBound..<end])
    }

    /// The same address gives the same id every time, so favourites survive a refresh.
    static func stableID(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 36)
    }

    static func splitEpisode(_ name: String) -> (show: String, season: Int, number: Int)? {
        guard let match = name.range(of: #"[Ss]\d{1,2}\s?[Ee]\d{1,4}"#, options: .regularExpression) else { return nil }
        let numbers = name[match].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let show = name[..<match.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " -._|:"))
        guard numbers.count == 2, !show.isEmpty else { return nil }
        return (show, numbers[0], numbers[1])
    }

    public static func parse(_ text: String) -> PlaylistCatalogue {
        var result = PlaylistCatalogue()
        var info: String?
        text.enumerateLines { raw, _ in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXTINF") {
                info = line
                return
            }
            guard !line.isEmpty, !line.hasPrefix("#") else { return }
            defer { info = nil }
            guard let details = info, let link = URL(string: line), let scheme = link.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { return }
            // The name follows the last quoted attribute; it can contain commas itself.
            let tail = details.lastIndex(of: "\"").map { details[details.index(after: $0)...] } ?? details[...]
            let name = tail.firstIndex(of: ",").map { tail[tail.index(after: $0)...].trimmingCharacters(in: .whitespaces) } ?? ""
            let poster = URL(string: attribute("tvg-logo", in: details)).flatMap { $0.scheme == nil ? nil : $0 }
            let group = attribute("group-title", in: details)
            let type = link.pathExtension.lowercased()
            let id = stableID(line)
            let isFile = ["mp4", "mkv", "avi", "m4v", "mov"].contains(type)

            if isFile || link.path.contains("/series/"), let part = splitEpisode(name) {
                let show = stableID(group + "|" + part.show)
                if result.episodes[show] == nil {
                    result.items.append(MediaItem(id: show, kind: .series, name: part.show, category: group, poster: poster))
                }
                result.episodes[show, default: []].append(
                    MediaEpisode(id: id, season: part.season, number: part.number, title: name, fileType: type, link: link))
            } else {
                let kind: MediaKind = isFile || link.path.contains("/movie/") ? .movie : .live
                result.items.append(MediaItem(id: id, kind: kind, name: name.isEmpty ? link.lastPathComponent : name,
                                              category: group, poster: poster, fileType: type.isEmpty ? nil : type, link: link))
            }
        }
        return result
    }
}

/// Favourites and progress. Holds no addresses or passwords.
public struct MediaShelf: Codable, Equatable, Sendable {
    public private(set) var favorites: [MediaItem] = []
    public private(set) var watching: [WatchEntry] = []

    public init() {}

    public func isFavorite(_ item: MediaItem) -> Bool { favorites.contains { $0.key == item.key } }

    public mutating func toggleFavorite(_ item: MediaItem) {
        if isFavorite(item) { favorites.removeAll { $0.key == item.key } } else { favorites.insert(item, at: 0) }
    }

    public mutating func record(_ entry: WatchEntry) {
        watching.removeAll { $0.id == entry.id }
        // A finished film leaves the list. A series stays, so its next episode is one tap away.
        let finished = entry.duration > 0 && entry.position > entry.duration * 0.95
        if finished && entry.item.kind == .movie { return }
        watching.insert(entry, at: 0)
        if watching.count > 40 { watching.removeLast(watching.count - 40) }
    }

    public mutating func forget(_ id: String) { watching.removeAll { $0.id == id } }

    public func position(of item: MediaItem, episode: MediaEpisode?) -> Double {
        guard let entry = watching.first(where: { $0.id == item.key }), entry.episode?.id == episode?.id,
              entry.fraction < 0.95 else { return 0 }
        return entry.position
    }
}
