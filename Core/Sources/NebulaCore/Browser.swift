import Foundation

public struct StreamingService: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let url: URL
    public let domains: [String]
    /// Protected services may refuse an in-app browser; offer their official app.
    public let usesDRM: Bool

    public func matches(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    public static let builtIn: [StreamingService] = [
        StreamingService(id: "youtube", name: "YouTube", url: URL(string: "https://m.youtube.com")!,
                         domains: ["youtube.com", "youtu.be"], usesDRM: false),
        StreamingService(id: "netflix", name: "Netflix", url: URL(string: "https://www.netflix.com")!,
                         domains: ["netflix.com"], usesDRM: true),
        StreamingService(id: "disney", name: "Disney+", url: URL(string: "https://www.disneyplus.com")!,
                         domains: ["disneyplus.com"], usesDRM: true),
        StreamingService(id: "prime", name: "Prime Video", url: URL(string: "https://www.primevideo.com")!,
                         domains: ["primevideo.com"], usesDRM: true),
        StreamingService(id: "vimeo", name: "Vimeo", url: URL(string: "https://vimeo.com")!,
                         domains: ["vimeo.com"], usesDRM: false),
        StreamingService(id: "twitch", name: "Twitch", url: URL(string: "https://m.twitch.tv")!,
                         domains: ["twitch.tv"], usesDRM: false)
    ]
}

public enum AddressResolver {
    /// Turns address-bar text into a web address. Only http(s) is ever returned.
    public static func resolve(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.contains("://") {
            guard var parts = URLComponents(string: text),
                  let scheme = parts.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  parts.host?.isEmpty == false else { return nil }
            parts.scheme = "https"
            return parts.url
        }

        let host = text.split(separator: "/", maxSplits: 1).first.map(String.init) ?? text
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-"))
        let looksLikeHost = !text.contains(" ") && host.contains(".") && !host.hasPrefix(".")
            && !host.hasSuffix(".") && host.unicodeScalars.allSatisfy { allowed.contains($0) }
        if looksLikeHost, let url = URL(string: "https://" + text) { return url }

        var search = URLComponents(string: "https://duckduckgo.com/")!
        search.queryItems = [URLQueryItem(name: "q", value: text)]
        return search.url
    }
}

public struct BrowserTab: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var url: URL?
    public var title: String
}

public struct SavedPage: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var url: URL
    public var title: String
    public var date: Date
}

public struct Workspace: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var pages: [URL]
    public var layout: PaneLayout
}

public struct BrowserState: Codable, Equatable, Sendable {
    public static let maximumTabs = 12
    public static let maximumHistory = 500

    public private(set) var tabs: [BrowserTab]
    public private(set) var selectedID: UUID
    public private(set) var bookmarks: [SavedPage] = []
    public private(set) var history: [SavedPage] = []
    public private(set) var workspaces: [Workspace] = []
    public var layout: PaneLayout = .single

    public init() {
        let tab = BrowserTab(id: UUID(), url: nil, title: "")
        tabs = [tab]
        selectedID = tab.id
    }

    public var selected: BrowserTab { tabs.first { $0.id == selectedID } ?? tabs[0] }

    /// Guards against a damaged saved session.
    public mutating func repair() {
        if tabs.isEmpty { tabs = [BrowserTab(id: UUID(), url: nil, title: "")] }
        if !tabs.contains(where: { $0.id == selectedID }) { selectedID = tabs[0].id }
    }

    @discardableResult
    public mutating func newTab(url: URL? = nil) -> UUID {
        if tabs.count >= Self.maximumTabs, let oldest = tabs.first(where: { $0.id != selectedID }) {
            tabs.removeAll { $0.id == oldest.id }
        }
        let tab = BrowserTab(id: UUID(), url: url, title: "")
        tabs.append(tab)
        selectedID = tab.id
        return tab.id
    }

    public mutating func close(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        if tabs.isEmpty {
            newTab()
        } else if selectedID == id {
            selectedID = tabs[min(index, tabs.count - 1)].id
        }
    }

    public mutating func select(_ id: UUID) {
        if tabs.contains(where: { $0.id == id }) { selectedID = id }
    }

    public mutating func update(tab id: UUID, url: URL?, title: String?) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        if let url { tabs[index].url = url }
        if let title { tabs[index].title = title }
    }

    public mutating func recordVisit(url: URL, title: String, date: Date = Date()) {
        guard url.scheme == "https" || url.scheme == "http" else { return }
        if history.first?.url == url {
            if !title.isEmpty { history[0].title = title }
            history[0].date = date
            return
        }
        history.insert(SavedPage(id: UUID(), url: url, title: title, date: date), at: 0)
        if history.count > Self.maximumHistory { history.removeLast(history.count - Self.maximumHistory) }
    }

    /// Forgets history and open tabs. Bookmarks and workspaces stay.
    public mutating func clearSession() {
        history.removeAll()
        tabs = []
        repair()
    }

    public func isBookmarked(_ url: URL?) -> Bool { bookmarks.contains { $0.url == url } }

    public mutating func toggleBookmark(url: URL, title: String, date: Date = Date()) {
        if isBookmarked(url) {
            bookmarks.removeAll { $0.url == url }
        } else {
            bookmarks.insert(SavedPage(id: UUID(), url: url, title: title, date: date), at: 0)
        }
    }

    /// Returns false when there is no page to save.
    @discardableResult
    public mutating func saveWorkspace(name: String) -> Bool {
        let pages = tabs.compactMap(\.url)
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pages.isEmpty, !cleaned.isEmpty else { return false }
        workspaces.append(Workspace(id: UUID(), name: cleaned, pages: pages, layout: layout))
        return true
    }

    public mutating func openWorkspace(_ id: UUID) {
        guard let workspace = workspaces.first(where: { $0.id == id }), !workspace.pages.isEmpty else { return }
        tabs = workspace.pages.prefix(Self.maximumTabs).map { BrowserTab(id: UUID(), url: $0, title: "") }
        selectedID = tabs[0].id
        layout = workspace.layout
    }

    public mutating func deleteWorkspace(_ id: UUID) { workspaces.removeAll { $0.id == id } }

    /// Tabs shown on the external display. The selected tab is always one of them.
    public func paneTabs() -> [BrowserTab] {
        var panes = Array(tabs.prefix(layout.count))
        if !panes.contains(where: { $0.id == selectedID }), !panes.isEmpty {
            panes[panes.count - 1] = selected
        }
        return panes
    }

    public func recentServices(limit: Int = 3) -> [StreamingService] {
        var found: [StreamingService] = []
        for page in history {
            if let service = StreamingService.builtIn.first(where: { $0.matches(page.url) }),
               !found.contains(service) {
                found.append(service)
                if found.count == limit { break }
            }
        }
        return found
    }
}
