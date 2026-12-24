import NebulaCore
import SwiftUI

extension MediaKind {
    var title: LocalizedStringKey {
        switch self {
        case .live: return "Channels"
        case .movie: return "Films"
        case .series: return "Series"
        }
    }

    var symbol: String {
        switch self {
        case .live: return "antenna.radiowaves.left.and.right"
        case .movie: return "film"
        case .series: return "rectangle.stack"
        }
    }
}

/// The person's own IPTV subscription.
struct CinemaView: View {
    @ObservedObject private var store = IPTVStore.shared
    @ObservedObject private var player = PlayerEngine.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @State private var showingPlayer = false

    var body: some View {
        NavigationStack {
            Group {
                if store.account == nil { IPTVSignInView() } else { IPTVBrowseView() }
            }
            .background(Theme.background)
            .navigationTitle("Cinema")
            .navigationDestination(for: MediaItem.self) { SeriesView(item: $0) }
        }
        .safeAreaInset(edge: .bottom) {
            if let video = player.video { nowPlaying(video) }
        }
        .sheet(isPresented: $showingPlayer) { PlayerSheet() }
        .onChange(of: player.video?.id) { _, id in if id != nil, AppModel.shared.tab == .cinema { showingPlayer = true } }
    }

    private func nowPlaying(_ video: LibraryVideo) -> some View {
        HStack(spacing: 14) {
            Button { showingPlayer = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.tv.fill").foregroundStyle(Theme.accent)
                    Text(verbatim: video.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            if display.info != nil {
                Button {
                    display.showHome = true
                    AppModel.shared.tab = .home
                } label: { Image(systemName: "house.fill") }
                    .accessibilityLabel(Text("Home screen on the glasses"))
            }
            Button { player.togglePlay() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                .accessibilityLabel(Text("Play or pause"))
            Button { player.close() } label: { Image(systemName: "xmark") }
                .accessibilityLabel(Text("Close video"))
        }
        .buttonStyle(.plain)
        .padding(16)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

struct PlayerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var player = PlayerEngine.shared
    @ObservedObject private var store = IPTVStore.shared
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PlayerSurface()
                    TransportControls()
                    if let next = store.nextEpisode {
                        Button { store.playNext() } label: {
                            Label {
                                Text(verbatim: String(localized: "Next episode") + " \(next.season)×\(next.number)")
                            } icon: {
                                Image(systemName: "forward.end.fill")
                            }
                        }
                    }
                }
                Section("Video quality") {
                    Toggle("Enhancement", isOn: $model.enhancementOn)
                    if model.enhancementOn { SuperResolutionControls() }
                    if !model.upscaled.isEmpty {
                        LabeledContent("Resolution now") {
                            Text(verbatim: model.upscaled).monospacedDigit().environment(\.layoutDirection, .leftToRight)
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(model.profiles.all) { profile in
                                Chip(selected: model.activeProfileID == profile.id) { model.apply(profile) } label: {
                                    ProfileName(profile: profile)
                                }
                            }
                        }
                    }
                }
                PlaybackOptions()
            }
            .nebulaList()
            .navigationTitle(Text(verbatim: player.video?.title ?? ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .onChange(of: player.video == nil) { _, closed in if closed { dismiss() } }
    }
}

struct Chip<Title: View>: View {
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Title

    var body: some View {
        Button(action: action) {
            label()
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.black : Color.primary)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(selected ? Theme.accent : Theme.raised, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct IPTVSignInView: View {
    private enum Way: Hashable { case account, playlist }

    @ObservedObject private var store = IPTVStore.shared
    @State private var way = Way.account
    @State private var server = ""
    @State private var user = ""
    @State private var password = ""
    @State private var link = ""

    private var candidate: IPTVAccount? {
        way == .account ? .xtream(address: server, user: user, password: password) : .playlist(address: link)
    }

    var body: some View {
        Form {
            Section {
                Picker("Sign-in type", selection: $way) {
                    Text("Account").tag(Way.account)
                    Text("Playlist link").tag(Way.playlist)
                }
                .pickerStyle(.segmented)
                if way == .account {
                    TextField("Server address", text: $server).keyboardType(.URL).textContentType(.URL)
                    TextField("User name", text: $user).textContentType(.username)
                    SecureField("Password", text: $password).textContentType(.password)
                } else {
                    TextField("Playlist address (M3U)", text: $link).keyboardType(.URL)
                }
            } header: {
                Text("Your IPTV subscription")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Use the details your provider gave you. NEBULA has no channels or films of its own.")
                    if let candidate, candidate.isUnencrypted {
                        Label("This provider's address is not encrypted, so others on the same network could read the password. Use https if your provider offers it.",
                              systemImage: "lock.open")
                    }
                    if let problem = store.problem { Text(L(problem.rawValue)).foregroundStyle(.red) }
                }
            }
            Button {
                if let candidate { Task { await store.signIn(candidate) } }
            } label: {
                HStack {
                    Spacer()
                    if store.loading { ProgressView() } else { Text("Sign in").fontWeight(.semibold) }
                    Spacer()
                }
            }
            .disabled(candidate == nil || store.loading)
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .nebulaList()
    }
}

struct IPTVBrowseView: View {
    nonisolated private static let favorites = "\u{1}favorites"

    @ObservedObject private var store = IPTVStore.shared
    @State private var kind = MediaKind.movie
    @State private var category = ""
    @State private var query = ""
    @State private var shown: [MediaItem] = []

    private struct Request: Equatable {
        var kind: MediaKind
        var category: String
        var query: String
        var count: Int
        var favorites: Int
    }

    private var request: Request {
        Request(kind: kind, category: category, query: query, count: store.items[kind]?.count ?? -1,
                favorites: store.shelf.favorites.count)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                Picker("Section", selection: $kind) {
                    ForEach(MediaKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                if !store.shelf.watching.isEmpty, query.isEmpty { watching }
                chips
                if let problem = store.problem {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L(problem.rawValue)).foregroundStyle(.secondary)
                        Button("Try again") { Task { await store.load(kind) } }
                    }
                    .padding(.horizontal, 16)
                } else if store.items[kind] == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                } else if shown.isEmpty {
                    Text("Nothing here").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(40)
                } else if kind == .live {
                    channels
                } else {
                    posters
                }
            }
            .padding(.vertical, 12)
        }
        .searchable(text: $query, prompt: Text("Search"))
        .refreshable { await store.refresh(kind) }
        .task(id: kind) {
            category = ""
            await store.load(kind)
            // Another section may still have been loading.
            while store.items[kind] == nil, store.problem == nil, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                await store.load(kind)
            }
        }
        .task(id: request) {
            try? await Task.sleep(for: .milliseconds(query.isEmpty ? 0 : 250))
            guard !Task.isCancelled else { return }
            let kind = kind, category = category, words = query
            let all = category == Self.favorites ? store.shelf.favorites : store.items[kind] ?? []
            let result = await Task.detached(priority: .userInitiated) {
                all.filter { item in
                    item.kind == kind
                        && (category.isEmpty || category == IPTVBrowseView.favorites || item.category == category)
                        && (words.isEmpty || item.name.localizedStandardContains(words))
                }
            }.value
            if !Task.isCancelled { shown = result }
        }
        .toolbar {
            Menu {
                if let account = store.account { Text(verbatim: account.host) }
                if let expires = store.expires {
                    Text(verbatim: String(localized: "Ends") + " " + expires.formatted(date: .abbreviated, time: .omitted))
                }
                Button("Refresh the list") { Task { await store.refresh(kind) } }
                Button("Sign out of IPTV", role: .destructive) { store.signOut() }
            } label: {
                Image(systemName: "person.crop.circle")
            }
            .accessibilityLabel(Text("Account"))
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                Chip(selected: category.isEmpty) { category = "" } label: { Text("All") }
                Chip(selected: category == Self.favorites) { category = Self.favorites } label: {
                    Label("Favorites", systemImage: "heart.fill")
                }
                ForEach(store.categories[kind] ?? []) { group in
                    Chip(selected: category == group.id) { category = group.id } label: { Text(verbatim: group.name) }
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 38)
    }

    private var watching: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Continue watching").font(.headline).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(store.shelf.watching) { entry in
                        Button { Task { await store.play(entry.item, episode: entry.episode) } } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Poster(item: entry.item).frame(width: 110, height: entry.item.kind == .live ? 110 : 165)
                                    .overlay(alignment: .bottom) {
                                        if entry.fraction > 0 {
                                            ProgressView(value: entry.fraction).tint(Theme.accent).padding(8)
                                        }
                                    }
                                Text(verbatim: entry.item.name).font(.caption).lineLimit(1)
                                if let episode = entry.episode {
                                    Text(verbatim: "\(episode.season)×\(episode.number)").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 110)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Remove", role: .destructive) { store.forget(entry) } }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var channels: some View {
        ForEach(shown) { item in
            Button { Task { await store.play(item) } } label: {
                HStack(spacing: 14) {
                    Poster(item: item).frame(width: 54, height: 54)
                    Text(verbatim: item.name).lineLimit(2)
                    Spacer(minLength: 0)
                    if store.shelf.isFavorite(item) { Image(systemName: "heart.fill").foregroundStyle(Theme.accent) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .contextMenu { FavoriteButton(item: item) }
        }
    }

    private var posters: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 18) {
            ForEach(shown) { item in
                if item.kind == .series {
                    NavigationLink(value: item) { card(item) }.contextMenu { FavoriteButton(item: item) }
                } else {
                    Button { Task { await store.play(item) } } label: { card(item) }.contextMenu { FavoriteButton(item: item) }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    private func card(_ item: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Poster(item: item).aspectRatio(2 / 3, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if let rating = item.rating {
                        Text(verbatim: "★ " + rating.prefix(3)).font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.black.opacity(0.7), in: Capsule())
                            .padding(6)
                    }
                }
            Text(verbatim: item.name).font(.caption).lineLimit(2).multilineTextAlignment(.leading)
        }
    }
}

struct FavoriteButton: View {
    @ObservedObject private var store = IPTVStore.shared
    let item: MediaItem

    var body: some View {
        Button { store.toggleFavorite(item) } label: {
            if store.shelf.isFavorite(item) {
                Label("Remove from favorites", systemImage: "heart.slash")
            } else {
                Label("Add to favorites", systemImage: "heart")
            }
        }
    }
}

struct Poster: View {
    let item: MediaItem

    var body: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Theme.raised)
            .overlay {
                AsyncImage(url: item.poster) { phase in
                    if let image = phase.image {
                        image.resizable().aspectRatio(contentMode: item.kind == .live ? .fit : .fill)
                            .padding(item.kind == .live ? 6 : 0)
                    } else {
                        Image(systemName: item.kind.symbol).font(.title3).foregroundStyle(.tertiary)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct SeriesView: View {
    @ObservedObject private var store = IPTVStore.shared
    let item: MediaItem
    @State private var detail: SeriesDetail?
    @State private var failed = false
    @State private var season = 1

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 16) {
                    Poster(item: item).frame(width: 110, height: 165)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: item.name).font(.title3.bold())
                        if let plot = detail?.plot, !plot.isEmpty {
                            Text(verbatim: plot).font(.footnote).foregroundStyle(.secondary).lineLimit(7)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }
            if let detail {
                if detail.seasons.count > 1 {
                    Picker("Season", selection: $season) {
                        ForEach(detail.seasons, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                    }
                }
                Section("Episodes") {
                    ForEach(detail.episodes.filter { $0.season == season }) { episode in
                        Button { Task { await store.play(item, episode: episode) } } label: {
                            HStack(spacing: 14) {
                                Text(verbatim: "\(episode.number)").monospacedDigit().foregroundStyle(Theme.accent).frame(width: 30)
                                Text(verbatim: episode.title.isEmpty ? item.name : episode.title).lineLimit(2)
                                Spacer(minLength: 0)
                                if store.shelf.watching.contains(where: { $0.id == item.key && $0.episode?.id == episode.id }) {
                                    Image(systemName: "eye.fill").font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            } else if failed {
                Text("The episodes could not be loaded").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .nebulaList()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { FavoriteButton(item: item) }
        .task {
            detail = await store.detail(of: item)
            failed = detail == nil
            season = store.shelf.watching.first { $0.id == item.key }?.episode?.season ?? detail?.seasons.first ?? 1
        }
    }
}
