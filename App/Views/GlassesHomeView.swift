import NebulaCore
import SwiftUI

private struct SpotMapKey: EnvironmentKey {
    static let defaultValue: SpotMap? = nil
}

extension EnvironmentValues {
    /// The surface that a clickable view belongs to. Nil means the home screen.
    var spotMap: SpotMap? {
        get { self[SpotMapKey.self] }
        set { self[SpotMapKey.self] = newValue }
    }
}

/// Makes a view clickable with the glasses' pointer. The action gets how far along the view it was clicked.
struct Clickable: ViewModifier {
    @Environment(\.spotMap) private var map
    let fixed: Bool
    let grows: Bool
    let radius: CGFloat
    let action: (CGFloat) -> Void

    func body(content: Content) -> some View {
        let map = map ?? GlassesHome.shared.map
        content.modifier(Spot(hover: map.hover, map: map, fixed: fixed, grows: grows, radius: radius, action: action))
    }
}

private struct Spot: ViewModifier {
    @ObservedObject var hover: SpotMap.Hover
    @State private var id = UUID()
    @State private var frame = CGRect.zero
    let map: SpotMap
    let fixed: Bool
    let grows: Bool
    let radius: CGFloat
    let action: (CGFloat) -> Void

    func body(content: Content) -> some View {
        let active = hover.spot == id
        content
            .overlay {
                RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.accent, lineWidth: 3).opacity(active ? 1 : 0)
            }
            .scaleEffect(active && grows ? 1.06 : 1)
            .animation(.easeOut(duration: 0.12), value: active)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(fixed ? "screen" : "canvas")) } action: { next in
                frame = next
                map.place(id, frame: next, fixed: fixed, action: action)
            }
            .onAppear {
                if frame != .zero { map.place(id, frame: frame, fixed: fixed, action: action) }
            }
            .onDisappear { map.remove(id) }
    }
}

extension View {
    func clickable(fixed: Bool = false, grows: Bool = true, radius: CGFloat = 18,
                   _ action: @escaping () -> Void) -> some View {
        modifier(Clickable(fixed: fixed, grows: grows, radius: radius) { _ in action() })
    }

    func clickableBar(fixed: Bool = false, radius: CGFloat, _ action: @escaping (CGFloat) -> Void) -> some View {
        modifier(Clickable(fixed: fixed, grows: false, radius: radius, action: action))
    }
}

/// An app's symbol, or the icon or first letter of one that the person added. It fills its frame.
struct AppIcon: View {
    let app: WebApp
    let size: CGFloat

    var body: some View {
        Group {
            if app.isOwn {
                AsyncImage(url: app.icon) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Text(verbatim: String(app.name.prefix(1)).uppercased()).font(.system(size: size * 0.45, weight: .bold))
                    }
                }
            } else {
                Image(systemName: app.symbol).font(.system(size: size * 0.39))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .background(Color(rgb: app.colour).gradient)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.29))
    }
}

private extension View {
    func panel(_ u: CGFloat) -> some View {
        padding(22 * u)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 28 * u))
            .overlay(RoundedRectangle(cornerRadius: 28 * u).strokeBorder(Theme.line))
    }
}

/// Every length is for a display 1920 points wide and is multiplied by u for others.
struct GlassesHomeView: View {
    private static let width: CGFloat = 2534
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        GeometryReader { space in
            let u = space.size.width / 1920
            let height = space.size.height
            ZStack(alignment: .topLeading) {
                Color.black
                HStack(alignment: .top, spacing: 32 * u) {
                    HomeSettings(u: u).environment(\.layoutDirection, direction).frame(width: 430 * u)
                    HomeCentre(u: u).environment(\.layoutDirection, direction).frame(width: 1400 * u)
                    HomeApps(u: u, rows: height > 1150 * u ? 5 : 4).environment(\.layoutDirection, direction).frame(width: 520 * u)
                }
                .padding(.horizontal, 60 * u)
                .padding(.top, 56 * u)
                .padding(.bottom, 176 * u)
                .frame(width: Self.width * u, height: height, alignment: .topLeading)
                .coordinateSpace(.named("canvas"))
                .modifier(Slide(extra: Self.width * u - space.size.width))
                HomeDock(u: u)
                    .frame(width: space.size.width, height: height - 30 * u, alignment: .bottom)
            }
            .frame(width: space.size.width, height: height, alignment: .topLeading)
            .clipped()
            .coordinateSpace(.named("screen"))
            .onChange(of: space.size, initial: true) { _, size in
                GlassesHome.shared.map.size = size
                GlassesHome.shared.extra = Self.width * size.width / 1920 - size.width
            }
        }
        .environment(\.layoutDirection, .leftToRight)   // positions; the panels keep the person's direction
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }
}

private struct Slide: ViewModifier {
    @ObservedObject private var pan = GlassesHome.shared.pan
    let extra: CGFloat

    func body(content: Content) -> some View { content.offset(x: -pan.value * extra) }
}

// MARK: Dock

/// Always on the home screen; over pages and films it comes when the pointer asks for it.
struct HomeDock: View {
    @ObservedObject private var shelf = AppShelf.shared
    let u: CGFloat

    private static let fixedItems = 7

    /// The width at u = 1.
    static func width(recent: Int) -> CGFloat {
        let items = CGFloat(fixedItems + recent)
        return items * 84 + (items - 1) * 18 + 32 + (recent > 0 ? 20 : 0)
    }

    var body: some View {
        HStack(spacing: 18 * u) {
            item("house.fill", "Home", 0xB07A2A) { GlassesHome.shared.show(.start) }
            item("globe", "Browser", 0x2F7FB8) { GlassesHome.shared.open(nil) }
            item("play.tv.fill", "Cinema", 0x8E1B22) { GlassesHome.shared.show(.cinema) }
            item("magnifyingglass", "Search", 0x4A5260) { GlassesHome.shared.search() }
            item("macwindow.on.rectangle", "Open pages", 0x167A6B) { GlassesHome.shared.show(.pages) }
            item("sparkles", "Claude", 0xB5603F) { GlassesHome.shared.open(URL(string: "https://claude.ai")) }
            item("iphone", "iPhone mirror", 0x4B57B8) { DisplayCoordinator.shared.mirrorPhone = true }
            if !shelf.recent.isEmpty {
                Capsule().fill(Color.white.opacity(0.18)).frame(width: 2 * u, height: 52 * u)
                ForEach(shelf.recent) { app in
                    AppIcon(app: app, size: 84 * u)
                        .clickable(fixed: true, radius: 24 * u) {
                            GlassesBar.shared.hideDock()
                            GlassesHome.shared.openApp(app)
                        }
                        .accessibilityLabel(Text(verbatim: app.name))
                }
            }
        }
        .padding(16 * u)
        .background(Theme.card.opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1.5))
    }

    private func item(_ symbol: String, _ title: LocalizedStringKey, _ colour: UInt32,
                      action: @escaping () -> Void) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 34 * u, weight: .medium))
            .frame(width: 84 * u, height: 84 * u)
            .background(Color(rgb: colour).gradient, in: Circle())
            .clickable(fixed: true, radius: 42 * u) {
                GlassesBar.shared.hideDock()
                action()
            }
            .accessibilityLabel(Text(title))
    }
}

// MARK: Apps

private struct HomeApps: View {
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var shelf = AppShelf.shared
    @State private var sheet = 0
    let u: CGFloat
    let rows: Int

    var body: some View {
        // The last place on every sheet is the add button.
        let perSheet = rows * 4 - 1
        let sheets = max((shelf.apps.count + perSheet - 1) / perSheet, 1)
        let now = min(sheet, sheets - 1)
        VStack(alignment: .leading, spacing: 20 * u) {
            HStack {
                Text("Apps").font(.system(size: 26 * u, weight: .bold))
                Spacer()
                if sheets > 1 {
                    RoundKey(symbol: "chevron.up", u: u * 0.8) { sheet = max(now - 1, 0) }
                    RoundKey(symbol: "chevron.down", u: u * 0.8) { sheet = min(now + 1, sheets - 1) }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8 * u), count: 4), spacing: 18 * u) {
                ForEach(shelf.apps.dropFirst(now * perSheet).prefix(perSheet)) { app in
                    VStack(spacing: 8 * u) {
                        AppIcon(app: app, size: 82 * u)
                            .clickable(radius: 24 * u) { GlassesHome.shared.open(app.url) }
                        Text(verbatim: app.name).font(.system(size: 18 * u)).lineLimit(1).foregroundStyle(.secondary)
                    }
                }
                VStack(spacing: 8 * u) {
                    Image(systemName: "plus")
                        .font(.system(size: 34 * u, weight: .semibold)).foregroundStyle(Theme.accent)
                        .frame(width: 82 * u, height: 82 * u)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 24 * u))
                        .clickable(radius: 24 * u) { GlassesHome.shared.beginAdding() }
                    Text("Add").font(.system(size: 18 * u)).lineLimit(1).foregroundStyle(.secondary)
                }
            }
            if !browser.state.bookmarks.isEmpty {
                Text("Favorites").font(.system(size: 26 * u, weight: .bold))
                VStack(spacing: 8 * u) {
                    ForEach(browser.state.bookmarks.prefix(3)) { page in
                        HStack(spacing: 12 * u) {
                            Image(systemName: "star.fill").foregroundStyle(Theme.accent)
                            Text(verbatim: page.title.isEmpty ? page.url.host ?? "" : page.title).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 20 * u))
                        .padding(.horizontal, 16 * u)
                        .frame(height: 48 * u)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 14 * u))
                        .clickable(grows: false, radius: 14 * u) { GlassesHome.shared.open(page.url) }
                    }
                }
            }
        }
        .panel(u)
    }
}

// MARK: Settings

private struct HomeSettings: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var browser = BrowserModel.shared
    let u: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 20 * u) {
            VStack(alignment: .leading, spacing: 10 * u) {
                Text("Settings").font(.system(size: 26 * u, weight: .bold))
                toggle("Enhancement", model.enhancementOn) { model.enhancementOn.toggle() }
                toggle("Super resolution", model.superResolution) { model.superResolution.toggle() }
                toggle("Block ads and trackers", browser.blockAds) { browser.blockAds.toggle() }
            }
            .panel(u)
            VStack(alignment: .leading, spacing: 10 * u) {
                Text("Lens edges").font(.system(size: 26 * u, weight: .bold))
                toggle("Correct pages too", model.correctPages) { model.correctPages.toggle() }
                choice("Straighten the edges", EdgeLevel.straighten, model.lens.edge) { model.lens.edge = $0 }
                choice("Remove the blue edge", EdgeLevel.blue, model.correction.blueRadial) { model.removeBlueEdge($0) }
            }
            .panel(u)
            VStack(alignment: .leading, spacing: 14 * u) {
                bar("Screen size", (model.screen.size - 0.5) / 0.5) { model.screen.size = 0.5 + 0.5 * $0 }
                bar("Soft edges", Double(model.lens.fade) / 0.1) { model.lens.fade = Float($0 * 0.1) }
                bar("Pointer size", (browser.pointerSize - 0.5) / 1.5) { browser.pointerSize = 0.5 + 1.5 * $0 }
            }
            .panel(u)
        }
    }

    private func toggle(_ title: LocalizedStringKey, _ on: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 21 * u)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Capsule().fill(on ? Theme.accent : Color.white.opacity(0.18))
                .frame(width: 58 * u, height: 32 * u)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? Color.black : .white).padding(4 * u)
                }
        }
        .padding(.horizontal, 12 * u)
        .frame(height: 50 * u)
        .contentShape(Rectangle())
        .clickable(grows: false, radius: 14 * u, action)
    }

    /// Each click goes on to the next level.
    private func choice(_ title: LocalizedStringKey, _ levels: [EdgeLevel], _ value: Float,
                        set: @escaping (Float) -> Void) -> some View {
        let index = levels.firstIndex { abs($0.value - value) < 0.001 }
        return HStack {
            Text(title).font(.system(size: 21 * u)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Group {
                if let index { Text(L(levels[index].title)) } else { Text("Custom") }
            }
            .font(.system(size: 19 * u, weight: .semibold))
            .foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 12 * u)
        .frame(height: 50 * u)
        .modifier(LevelClick(levels: levels, radius: 14 * u, set: set, current: value))
    }

    private func bar(_ title: LocalizedStringKey, _ value: Double, set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8 * u) {
            Text(title).font(.system(size: 19 * u)).foregroundStyle(.secondary)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Theme.raised
                    Theme.accent.opacity(0.85).frame(width: space.size.width * min(max(value, 0.02), 1))
                }
                .clipShape(RoundedRectangle(cornerRadius: 14 * u))
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(height: 44 * u)
            .clickableBar(radius: 14 * u) { set(Double($0)) }
        }
    }
}

/// Finds the next level from the value at the time of the click, not when the row was drawn.
private struct LevelClick: ViewModifier {
    final class Box { var value: Float = 0 }

    @State private var box = Box()
    let levels: [EdgeLevel]
    let radius: CGFloat
    let set: (Float) -> Void
    let current: Float

    func body(content: Content) -> some View {
        let box = box
        box.value = current
        return content.modifier(Clickable(fixed: false, grows: false, radius: radius) { _ in
            let index = levels.firstIndex { abs($0.value - box.value) < 0.001 } ?? levels.count - 1
            set(levels[(index + 1) % levels.count].value)
        })
    }
}

// MARK: Centre

private struct HomeCentre: View {
    @ObservedObject private var home = GlassesHome.shared
    let u: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 22 * u) {
            HStack(spacing: 10 * u) {
                tab("Home", home.page == .start) { home.page = .start }
                tab("Cinema", isCinema) { home.page = .cinema }
                tab("Open pages", home.page == .pages) { home.page = .pages }
                Spacer()
                TimelineView(.everyMinute) { context in
                    HStack(spacing: 18 * u) {
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.system(size: 22 * u)).foregroundStyle(.secondary)
                        Text(context.date, format: .dateTime.hour().minute())
                            .font(.system(size: 44 * u, weight: .semibold).monospacedDigit())
                    }
                }
            }
            .frame(height: 56 * u)
            switch home.page {
            case .start: HomeStart(u: u)
            case .cinema: HomeCinema(u: u)
            case .pages: HomePages(u: u)
            case .series(let item): HomeSeries(item: item, u: u).id(item.key)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var isCinema: Bool {
        if case .series = home.page { return true }
        return home.page == .cinema
    }

    private func tab(_ title: LocalizedStringKey, _ active: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 22 * u, weight: active ? .bold : .regular))
            .foregroundStyle(active ? Color.black : .white)
            .padding(.horizontal, 26 * u)
            .frame(height: 52 * u)
            .background(active ? Theme.accent : Theme.raised, in: Capsule())
            .clickable(grows: false, radius: 26 * u, action)
    }
}

private struct SearchPill: View {
    @ObservedObject private var home = GlassesHome.shared
    @ObservedObject private var browser = BrowserModel.shared
    let u: CGFloat
    let hint: LocalizedStringKey

    var body: some View {
        HStack(spacing: 14 * u) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            if home.query.isEmpty {
                Text(home.adding ? "Type the website's address, then press return" : hint).foregroundStyle(.secondary)
            } else {
                Text(verbatim: home.query)
            }
            if browser.typing { Rectangle().fill(Theme.accent).frame(width: 3 * u, height: 28 * u) }
            Spacer(minLength: 0)
        }
        .font(.system(size: 24 * u))
        .lineLimit(1)
        .padding(.horizontal, 24 * u)
        .frame(height: 64 * u)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        .clickable(grows: false, radius: 32 * u) { browser.typing = true }
    }
}

private struct HomeStart: View {
    @ObservedObject private var player = PlayerEngine.shared
    @ObservedObject private var store = IPTVStore.shared
    @ObservedObject private var browser = BrowserModel.shared
    let u: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 22 * u) {
            SearchPill(u: u, hint: "Search or enter a website")
            stage
            if !store.shelf.watching.isEmpty {
                Text("Continue watching").font(.system(size: 24 * u, weight: .bold))
                HStack(alignment: .top, spacing: 16 * u) {
                    ForEach(store.shelf.watching.prefix(7)) { entry in
                        HomePoster(item: entry.item, u: u, width: 182, height: 150) {
                            GlassesHome.shared.play(entry.item, episode: entry.episode)
                        }
                    }
                }
            }
        }
    }

    /// What is playing, else the last page, else a greeting.
    @ViewBuilder private var stage: some View {
        if let video = player.video {
            ZStack(alignment: .bottomLeading) {
                Color.black
                SystemVideoView()
                Text(verbatim: video.title)
                    .font(.system(size: 24 * u, weight: .semibold)).lineLimit(1)
                    .padding(.horizontal, 20 * u).padding(.vertical, 10 * u)
                    .background(.black.opacity(0.65), in: Capsule()).padding(20 * u)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28 * u))
            .frame(maxHeight: .infinity)
            .clickable(grows: false, radius: 28 * u) { GlassesHome.shared.backToVideo() }
        } else {
            VStack(spacing: 18 * u) {
                Text(verbatim: "NEBULA").font(.system(size: 76 * u, weight: .heavy)).tracking(14 * u)
                if browser.state.tabs.contains(where: { $0.url != nil }) {
                    Label {
                        Text("Resume session")
                    } icon: {
                        Image(systemName: "arrow.uturn.forward")
                    }
                    .font(.system(size: 24 * u, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 30 * u)
                    .frame(height: 62 * u)
                    .background(Theme.accent, in: Capsule())
                    .clickable(radius: 31 * u) { GlassesHome.shared.open(nil) }
                } else {
                    Text("Choose an app on the right").font(.system(size: 24 * u)).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [Theme.raised, Theme.card], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 28 * u))
        }
    }
}

private struct HomePoster: View {
    let item: MediaItem
    let u: CGFloat
    let width: CGFloat
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * u) {
            Poster(item: item).frame(width: width * u, height: height * u).clickable(radius: 14 * u, action)
            Text(verbatim: item.name).font(.system(size: 17 * u)).lineLimit(1).foregroundStyle(.secondary)
                .frame(width: width * u, alignment: .leading)
        }
    }
}

private struct Turner: View {
    @ObservedObject private var home = GlassesHome.shared
    let u: CGFloat
    let sheets: Int

    var body: some View {
        HStack(spacing: 10 * u) {
            RoundKey(symbol: "chevron.up", u: u) { home.turn(-1) }
            Text(verbatim: "\(min(home.sheet + 1, max(sheets, 1)))/\(max(sheets, 1))")
                .font(.system(size: 20 * u).monospacedDigit()).foregroundStyle(.secondary)
            RoundKey(symbol: "chevron.down", u: u) { home.turn(1) }
        }
        .onChange(of: sheets, initial: true) { _, count in home.sheets = count }
    }
}

private struct RoundKey: View {
    let symbol: String
    let u: CGFloat
    let action: () -> Void

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 20 * u, weight: .bold))
            .frame(width: 50 * u, height: 50 * u)
            .background(Theme.raised, in: Circle())
            .clickable(radius: 25 * u, action)
    }
}

private struct HomeCinema: View {
    @ObservedObject private var home = GlassesHome.shared
    @ObservedObject private var store = IPTVStore.shared
    @State private var shown: [MediaItem] = []
    let u: CGFloat

    private struct Request: Equatable {
        var kind: MediaKind
        var category: Int
        var query: String
        var count: Int
        var favorites: Int
    }

    private var groups: [MediaCategory] { store.categories[home.kind] ?? [] }

    var body: some View {
        if store.account == nil {
            VStack(spacing: 20 * u) {
                Image(systemName: "play.tv").font(.system(size: 70 * u)).foregroundStyle(Theme.accent)
                Text("Sign in to your IPTV on the iPhone").font(.system(size: 28 * u, weight: .semibold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 28 * u))
            .clickable(grows: false, radius: 28 * u) { AppModel.shared.tab = .cinema }
        } else {
            catalogue
        }
    }

    private var catalogue: some View {
        let sheets = (shown.count + 13) / 14
        return VStack(alignment: .leading, spacing: 18 * u) {
            HStack(spacing: 10 * u) {
                ForEach(MediaKind.allCases) { kind in
                    Text(kind.title)
                        .font(.system(size: 20 * u, weight: .semibold))
                        .foregroundStyle(home.kind == kind ? Color.black : .white)
                        .padding(.horizontal, 20 * u)
                        .frame(height: 50 * u)
                        .background(home.kind == kind ? Theme.accent : Theme.raised, in: Capsule())
                        .clickable(grows: false, radius: 25 * u) { home.kind = kind }
                }
                RoundKey(symbol: "minus", u: u) { home.changeCategory(-1) }
                Group {
                    if home.category == 0 { Text("All") } else if home.category == 1 { Text("Favorites") } else {
                        Text(verbatim: groups.indices.contains(home.category - 2) ? groups[home.category - 2].name : "")
                    }
                }
                .font(.system(size: 20 * u)).lineLimit(1).frame(width: 210 * u)
                RoundKey(symbol: "plus", u: u) { home.changeCategory(1) }
                SearchPill(u: u * 0.8, hint: "Search")
                Turner(u: u, sheets: sheets)
            }
            if store.problem != nil {
                Text("The provider could not be reached. Check the address and your connection.")
                    .font(.system(size: 24 * u)).foregroundStyle(.secondary)
            } else if store.items[home.kind] == nil {
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { space in
                    let tall = max((space.size.height / 2 - 40 * u) / u, 100)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(184 * u), spacing: 18 * u), count: 7),
                              alignment: .leading, spacing: 10 * u) {
                        ForEach(shown.dropFirst(home.sheet * 14).prefix(14)) { item in
                            HomePoster(item: item, u: u, width: 184, height: tall) { home.play(item) }
                        }
                    }
                }
            }
        }
        .onChange(of: groups.count, initial: true) { _, count in home.categoryCount = count + 2 }
        .task(id: home.kind) {
            await store.load(home.kind)
            // Another section may still have been loading.
            while store.items[home.kind] == nil, store.problem == nil, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                await store.load(home.kind)
            }
        }
        .task(id: Request(kind: home.kind, category: home.category, query: home.query,
                          count: store.items[home.kind]?.count ?? -1, favorites: store.shelf.favorites.count)) {
            let kind = home.kind, words = home.query
            let wanted = home.category > 1 && groups.indices.contains(home.category - 2) ? groups[home.category - 2].id : nil
            let all = home.category == 1 ? store.shelf.favorites : store.items[kind] ?? []
            let result = await Task.detached(priority: .userInitiated) {
                all.filter { item in
                    item.kind == kind && (wanted == nil || item.category == wanted)
                        && (words.isEmpty || item.name.localizedStandardContains(words))
                }
            }.value
            if !Task.isCancelled { shown = result }
        }
    }
}

private struct HomeSeries: View {
    @ObservedObject private var home = GlassesHome.shared
    @State private var detail: SeriesDetail?
    @State private var failed = false
    let item: MediaItem
    let u: CGFloat

    var body: some View {
        let episodes = detail?.episodes ?? []
        VStack(alignment: .leading, spacing: 20 * u) {
            HStack(spacing: 18 * u) {
                RoundKey(symbol: "arrow.uturn.backward", u: u) { home.page = .cinema }
                Text(verbatim: item.name).font(.system(size: 32 * u, weight: .bold)).lineLimit(1)
                Spacer()
                Turner(u: u, sheets: (episodes.count + 17) / 18)
            }
            if failed {
                Text("The episodes could not be loaded").font(.system(size: 24 * u)).foregroundStyle(.secondary)
            } else if detail == nil {
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14 * u), count: 3), spacing: 14 * u) {
                ForEach(episodes.dropFirst(home.sheet * 18).prefix(18)) { episode in
                    HStack(spacing: 16 * u) {
                        Text(verbatim: "\(episode.season)×\(episode.number)").foregroundStyle(Theme.accent).monospacedDigit()
                        Text(verbatim: episode.title.isEmpty ? item.name : episode.title).lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 20 * u))
                    .padding(.horizontal, 18 * u)
                    .frame(height: 78 * u)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18 * u))
                    .clickable(grows: false, radius: 18 * u) { home.play(item, episode: episode) }
                }
            }
        }
        .task {
            detail = await IPTVStore.shared.detail(of: item)
            failed = detail == nil
        }
    }
}

private struct HomePages: View {
    @ObservedObject private var browser = BrowserModel.shared
    let u: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 20 * u) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16 * u), count: 4), spacing: 16 * u) {
                ForEach(browser.state.tabs) { tab in
                    VStack(alignment: .leading, spacing: 8 * u) {
                        HStack {
                            Image(systemName: "globe").foregroundStyle(Theme.accent)
                            Spacer()
                            RoundKey(symbol: "xmark", u: u * 0.8) { browser.close(tab.id) }
                        }
                        TabTitle(tab: tab).font(.system(size: 20 * u, weight: .semibold))
                        Text(verbatim: tab.url?.host ?? "").font(.system(size: 17 * u)).lineLimit(1).foregroundStyle(.secondary)
                    }
                    .padding(18 * u)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 22 * u))
                    .clickable(grows: false, radius: 22 * u) {
                        browser.select(tab.id)
                        GlassesHome.shared.open(nil)
                    }
                }
            }
            if !browser.state.workspaces.isEmpty {
                Text("Workspaces").font(.system(size: 24 * u, weight: .bold))
                HStack(spacing: 14 * u) {
                    ForEach(browser.state.workspaces.prefix(6)) { workspace in
                        Text(verbatim: workspace.name)
                            .font(.system(size: 20 * u, weight: .semibold)).lineLimit(1)
                            .padding(.horizontal, 24 * u)
                            .frame(height: 56 * u)
                            .background(Theme.raised, in: Capsule())
                            .clickable(radius: 28 * u) {
                                browser.openWorkspace(workspace.id)
                                GlassesHome.shared.open(nil)
                            }
                    }
                }
            }
        }
    }
}
