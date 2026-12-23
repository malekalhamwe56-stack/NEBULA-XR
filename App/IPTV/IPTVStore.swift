import Foundation
import NebulaCore
import Security

/// Keeps the sign-in in the iPhone's Keychain. It is not backed up or synced to other devices.
enum AccountVault {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "nebula.iptv",
        kSecAttrAccount as String: "account"
    ]

    static func load() -> IPTVAccount? {
        var wanted = query
        wanted[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(wanted as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(IPTVAccount.self, from: data)
    }

    static func save(_ account: IPTVAccount?) {
        SecItemDelete(query as CFDictionary)
        guard let account, let data = try? JSONEncoder().encode(account) else { return }
        var entry = query
        entry[kSecValueData as String] = data
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(entry as CFDictionary, nil)
    }
}

/// The person's own IPTV subscription: sign-in, catalogue, favourites and progress.
/// The app comes with no channels or films of its own.
@MainActor
final class IPTVStore: ObservableObject {
    static let shared = IPTVStore()

    enum Problem: String {
        case unreachable = "The provider could not be reached. Check the address and your connection."
        case refused = "The provider refused this sign-in, or the subscription has ended."
        case unreadable = "The provider's answer could not be read."
    }

    @Published private(set) var account: IPTVAccount?
    @Published private(set) var expires: Date?
    @Published private(set) var shelf: MediaShelf
    @Published private(set) var items: [MediaKind: [MediaItem]] = [:]
    @Published private(set) var categories: [MediaKind: [MediaCategory]] = [:]
    @Published private(set) var loading = false
    @Published private(set) var problem: Problem?

    private var playlist: PlaylistCatalogue?
    private var details: [String: SeriesDetail] = [:]
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 40
        configuration.httpShouldSetCookies = false
        return URLSession(configuration: configuration)
    }()

    private init() {
        shelf = Storage.load(MediaShelf.self, "iptv.json") ?? MediaShelf()
        account = AccountVault.load()
    }

    private func fetch(_ url: URL?) async throws -> Data {
        guard let url else { throw URLError(.badURL) }
        let (data, response) = try await session.data(from: url)
        if let status = (response as? HTTPURLResponse)?.statusCode {
            if status == 401 || status == 403 { throw XtreamParser.Failure.refused }
            guard (200..<300).contains(status) else { throw URLError(.badServerResponse) }
        }
        return data
    }

    private func explain(_ error: Error) -> Problem {
        switch error {
        case XtreamParser.Failure.refused: return .refused
        case XtreamParser.Failure.badReply: return .unreadable
        default: return .unreachable
        }
    }

    // MARK: Account

    func signIn(_ candidate: IPTVAccount) async {
        guard !loading else { return }
        loading = true
        problem = nil
        defer { loading = false }
        do {
            switch candidate {
            case .xtream:
                expires = try XtreamParser.signIn(await fetch(candidate.api()))
            case .playlist(let url):
                let catalogue = try await download(url)
                guard !catalogue.items.isEmpty else { throw XtreamParser.Failure.badReply }
                show(catalogue)
            }
            account = candidate
            AccountVault.save(candidate)
        } catch {
            problem = explain(error)
        }
    }

    func signOut() {
        if PlayerEngine.shared.stream != nil { PlayerEngine.shared.close() }
        AccountVault.save(nil)
        account = nil
        expires = nil
        problem = nil
        shelf = MediaShelf()
        save()
        forgetCatalogue()
    }

    private func forgetCatalogue() {
        items = [:]
        categories = [:]
        details = [:]
        playlist = nil
    }

    // MARK: Catalogue

    private func download(_ url: URL) async throws -> PlaylistCatalogue {
        let data = try await fetch(url)
        return await Task.detached(priority: .userInitiated) {
            PlaylistCatalogue.parse(String(decoding: data, as: UTF8.self))
        }.value
    }

    private func show(_ catalogue: PlaylistCatalogue) {
        playlist = catalogue
        for kind in MediaKind.allCases {
            items[kind] = catalogue.items.filter { $0.kind == kind }
            categories[kind] = catalogue.categories(kind)
        }
    }

    func load(_ kind: MediaKind) async {
        guard let account, items[kind] == nil, !loading else { return }
        loading = true
        problem = nil
        defer { loading = false }
        do {
            switch account {
            case .playlist(let url):
                show(try await download(url))
            case .xtream:
                let names = [MediaKind.live: ("get_live_categories", "get_live_streams"),
                             .movie: ("get_vod_categories", "get_vod_streams"),
                             .series: ("get_series_categories", "get_series")][kind]!
                if expires == nil { expires = try? XtreamParser.signIn(await fetch(account.api())) }
                let groups = try await fetch(account.api(names.0))
                let list = try await fetch(account.api(names.1))
                // Catalogues can hold tens of thousands of entries, so they are read off the main thread.
                let result = try await Task.detached(priority: .userInitiated) {
                    (try XtreamParser.categories(groups), try XtreamParser.items(list, kind: kind))
                }.value
                categories[kind] = result.0
                items[kind] = result.1
            }
        } catch {
            problem = explain(error)
        }
    }

    func refresh(_ kind: MediaKind) async {
        forgetCatalogue()
        await load(kind)
    }

    func detail(of item: MediaItem) async -> SeriesDetail? {
        if let known = details[item.id] { return known }
        if let episodes = playlist?.episodes[item.id] {
            let detail = SeriesDetail(plot: "", episodes: episodes.sorted { ($0.season, $0.number) < ($1.season, $1.number) })
            details[item.id] = detail
            return detail
        }
        guard let account, let data = try? await fetch(account.api("get_series_info", ["series_id": item.id])),
              let detail = try? XtreamParser.series(data) else { return nil }
        details[item.id] = detail
        return detail
    }

    // MARK: Playing

    func play(_ item: MediaItem, episode: MediaEpisode? = nil) async {
        guard let account else { return }
        var item = item, episode = episode
        // Saved entries hold no address; playlist entries get theirs back from the list.
        if case .playlist = account {
            if playlist == nil { await load(item.kind) }
            if item.link == nil, let found = playlist?.items.first(where: { $0.key == item.key }) { item = found }
            if let wanted = episode, wanted.link == nil {
                episode = playlist?.episodes[item.id]?.first { $0.id == wanted.id }
            }
        }
        if item.kind == .series, episode == nil { return }
        let title = episode.map { "\(item.name) · \($0.season)×\($0.number)" } ?? item.name
        DisplayCoordinator.shared.showWeb = false
        DisplayCoordinator.shared.showVideo = true
        PlayerEngine.shared.open(.init(item: item, episode: episode), title: title,
                                 addresses: account.streams(for: item, episode: episode),
                                 from: shelf.position(of: item, episode: episode))
        if item.kind == .series { _ = await detail(of: item) }   // so the next episode is known
    }

    var nextEpisode: MediaEpisode? {
        guard let stream = PlayerEngine.shared.stream, let current = stream.episode,
              let episodes = details[stream.item.id]?.episodes,
              let index = episodes.firstIndex(where: { $0.id == current.id }), index + 1 < episodes.count else { return nil }
        return episodes[index + 1]
    }

    func playNext() {
        guard let next = nextEpisode, let item = PlayerEngine.shared.stream?.item else { return }
        Task { await play(item, episode: next) }
    }

    func record(_ stream: PlayerEngine.Stream, position: Double, duration: Double) {
        guard account != nil else { return }
        shelf.record(WatchEntry(item: stream.item, episode: stream.episode, position: position, duration: duration))
        save()
    }

    func toggleFavorite(_ item: MediaItem) {
        shelf.toggleFavorite(item)
        save()
    }

    func forget(_ entry: WatchEntry) {
        shelf.forget(entry.id)
        save()
    }

    private func save() { Storage.save(shelf, "iptv.json") }
}
