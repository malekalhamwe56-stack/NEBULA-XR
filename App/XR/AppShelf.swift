import Foundation
import NebulaCore

/// The apps on the home screens: the built-in ones, less those the person removed, and their own.
@MainActor
final class AppShelf: ObservableObject {
    static let shared = AppShelf()

    private struct Saved: Codable {
        var added: [WebApp] = []
        var hidden: Set<String> = []
        /// Identifiers, the latest first. Optional so that files from earlier versions still open.
        var recent: [String]?
    }

    @Published private var saved: Saved { didSet { Storage.save(saved, "apps.json") } }

    private init() { saved = Storage.load(Saved.self, "apps.json") ?? Saved() }

    var apps: [WebApp] { WebApp.builtIn.filter { !saved.hidden.contains($0.id) } + saved.added }
    var hasHidden: Bool { !saved.hidden.isEmpty }

    static let recentLimit = 5

    /// The apps used last, the latest first.
    var recent: [WebApp] {
        let all = apps
        return (saved.recent ?? []).compactMap { id in all.first { $0.id == id } }.prefix(Self.recentLimit).map { $0 }
    }

    nonisolated static func site(_ url: URL?) -> String {
        let host = url?.host?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Remembers the app that an opened address belongs to.
    func used(_ url: URL) {
        let same = apps.filter { Self.site($0.url) == Self.site(url) }
        guard let app = same.first(where: { $0.url == url }) ?? same.first, saved.recent?.first != app.id else { return }
        saved.recent = Array(([app.id] + (saved.recent ?? []).filter { $0 != app.id }).prefix(12))
    }

    func contains(_ url: URL?) -> Bool {
        guard let url else { return false }
        return saved.added.contains { $0.url == url }
    }

    /// Returns false when the address is not a website. A plain word becomes "word.com".
    @discardableResult
    func add(name: String, address: String) -> Bool {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return false }
        let full = text.contains(".") || text.contains("://") ? text : text + ".com"
        guard let url = URL(string: full.contains("://") ? full : "https://" + full),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host?.contains(".") == true else { return false }
        add(name: name, url: url)
        return true
    }

    func add(name: String, url: URL) {
        guard !contains(url) else { return }
        saved.added.append(WebApp(name: name, url: url))
    }

    func remove(_ app: WebApp) {
        if app.isOwn { saved.added.removeAll { $0.id == app.id } } else { saved.hidden.insert(app.id) }
    }

    func remove(_ url: URL) { saved.added.removeAll { $0.url == url } }
    func restoreBuiltIn() { saved.hidden = [] }
}
