import NebulaCore
import SwiftUI

/// Drawn over the page or the film on the glasses.
struct GlassesBarView: View {
    @ObservedObject private var bar = GlassesBar.shared
    @ObservedObject private var display = DisplayCoordinator.shared

    var body: some View {
        GeometryReader { space in
            let u = space.size.width / 1920
            ZStack(alignment: .top) {
                Color.clear
                if bar.visible {
                    Group {
                        if display.content == .web { PageBar(u: u) } else { FilmBar(u: u) }
                    }
                    .padding(12 * u)
                    .background(Theme.card.opacity(0.95), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5))
                    .padding(.top, 22 * u)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) {
                if bar.dockVisible {
                    HomeDock(u: u)
                        .padding(.bottom, 30 * u)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.18), value: bar.visible)
            .animation(.easeOut(duration: 0.18), value: bar.dockVisible)
            .coordinateSpace(.named("screen"))
            .onChange(of: space.size, initial: true) { _, size in bar.map.size = size }
        }
        .environment(\.spotMap, GlassesBar.shared.map)
        .environment(\.layoutDirection, .leftToRight)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }
}

private struct BarKey: View {
    let symbol: String
    let title: LocalizedStringKey
    let u: CGFloat
    var active = false
    let action: () -> Void

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 27 * u, weight: .medium))
            .foregroundStyle(active ? Color.black : .white)
            .frame(width: 70 * u, height: 70 * u)
            .background(active ? Theme.accent : Theme.raised, in: Circle())
            .clickable(fixed: true, radius: 35 * u, action)
            .accessibilityLabel(Text(title))
    }
}

private struct Gap: View {
    let u: CGFloat
    var body: some View { Capsule().fill(Color.white.opacity(0.16)).frame(width: 2, height: 40 * u) }
}

private struct PageBar: View {
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var bar = GlassesBar.shared
    @ObservedObject private var shelf = AppShelf.shared
    let u: CGFloat

    private static let layouts: [(PaneLayout, String)] = [
        (.single, "rectangle"), (.columns, "rectangle.split.2x1"), (.focus, "rectangle.leadinghalf.inset.filled"),
        (.grid, "rectangle.split.2x2"), (.six, "rectangle.split.3x1")
    ]

    var body: some View {
        HStack(spacing: 10 * u) {
            BarKey(symbol: "house.fill", title: "Home", u: u) { DisplayCoordinator.shared.showHome = true }
            if browser.videoFill {
                Gap(u: u)
                videoKeys
            } else {
                BarKey(symbol: "chevron.backward", title: "Back", u: u) { browser.goBack() }
                    .opacity(browser.canGoBack ? 1 : 0.35)
                BarKey(symbol: "arrow.clockwise", title: "Reload", u: u) { browser.reload() }
                Gap(u: u)
                if bar.video == .none { pageKeys } else { videoKeys }
            }
        }
    }

    @ViewBuilder private var videoKeys: some View {
        BarKey(symbol: "gobackward.10", title: "Back 10 seconds", u: u) { browser.skip(-10) }
        BarKey(symbol: bar.video == .paused ? "play.fill" : "pause.fill", title: "Play or pause", u: u) {
            browser.playPause()
            bar.soon()
        }
        BarKey(symbol: "goforward.10", title: "Forward 10 seconds", u: u) { browser.skip(10) }
        BarKey(symbol: "speaker.slash.fill", title: "Mute", u: u) { browser.toggleMute() }
        Text(verbatim: "\(bar.speed.formatted())×")
            .font(.system(size: 22 * u, weight: .bold).monospacedDigit())
            .frame(width: 84 * u, height: 70 * u)
            .background(Theme.raised, in: Capsule())
            .clickable(fixed: true, radius: 35 * u) { bar.nextSpeed() }
            .accessibilityLabel(Text("Playback speed"))
        BarKey(symbol: "pip.enter", title: "Small floating window", u: u) { browser.floatVideo() }
        BarKey(symbol: browser.videoFill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
               title: "Full-screen video", u: u, active: browser.videoFill) { browser.videoFill.toggle() }
    }

    @ViewBuilder private var pageKeys: some View {
        BarKey(symbol: "magnifyingglass", title: "Search", u: u) { GlassesHome.shared.search() }
        BarKey(symbol: "minus", title: "Zoom out", u: u) { browser.zoomBy(-0.1) }
        BarKey(symbol: "plus", title: "Zoom in", u: u) { browser.zoomBy(0.1) }
        Gap(u: u)
        ForEach(Self.layouts, id: \.1) { layout, symbol in
            BarKey(symbol: symbol, title: "Layout", u: u, active: browser.state.layout == layout) { browser.setLayout(layout) }
        }
        Gap(u: u)
        let saved = shelf.contains(browser.state.selected.url)
        BarKey(symbol: saved ? "checkmark" : "plus.app", title: "Add this page to the apps", u: u, active: saved) {
            guard let url = browser.state.selected.url else { return }
            if shelf.contains(url) { shelf.remove(url) } else { shelf.add(name: browser.state.selected.title, url: url) }
        }
    }
}

private struct FilmBar: View {
    @ObservedObject private var player = PlayerEngine.shared
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var store = IPTVStore.shared
    let u: CGFloat

    var body: some View {
        HStack(spacing: 10 * u) {
            BarKey(symbol: "house.fill", title: "Home", u: u) { DisplayCoordinator.shared.showHome = true }
            Gap(u: u)
            if player.duration > 0 {
                BarKey(symbol: "gobackward.10", title: "Back 10 seconds", u: u) { player.seek(to: player.time - 10) }
            }
            BarKey(symbol: player.isPlaying ? "pause.fill" : "play.fill", title: "Play or pause", u: u) { player.togglePlay() }
            if player.duration > 0 {
                BarKey(symbol: "goforward.10", title: "Forward 10 seconds", u: u) { player.seek(to: player.time + 10) }
                line
            } else if player.stream?.isLive == true {
                Text("Live").font(.system(size: 22 * u, weight: .bold)).foregroundStyle(Theme.accent).padding(.horizontal, 12 * u)
            }
            if store.nextEpisode != nil {
                BarKey(symbol: "forward.end.fill", title: "Next episode", u: u) { store.playNext() }
            }
            Gap(u: u)
            BarKey(symbol: "wand.and.stars", title: "Enhancement", u: u, active: model.enhancementOn) { model.enhancementOn.toggle() }
            BarKey(symbol: "rectangle.portrait.and.arrow.right", title: "Get ready to leave the app", u: u) { AwayMode.shared.begin() }
            BarKey(symbol: "xmark", title: "Close video", u: u) { player.close() }
        }
    }

    private var line: some View {
        ZStack(alignment: .leading) {
            Theme.raised
            Theme.accent.frame(width: 420 * u * min(max(player.time / max(player.duration, 1), 0), 1))
        }
        .frame(width: 420 * u, height: 26 * u)
        .clipShape(Capsule())
        .clickableBar(fixed: true, radius: 13 * u) { player.seek(to: Double($0) * player.duration) }
    }
}
