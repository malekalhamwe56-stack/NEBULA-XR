import NebulaCore
import SwiftUI

/// Drawn over the page or the film on the glasses.
struct GlassesBarView: View {
    @ObservedObject private var bar = GlassesBar.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @ObservedObject private var browser = BrowserModel.shared
    /// The copy for the other eye is only looked at.
    var copy = false
    private static let unused = SpotMap()

    var body: some View {
        GeometryReader { space in
            let u = space.size.width / 1920
            ZStack(alignment: .top) {
                Color.clear
                if bar.visible {
                    VStack(spacing: 10 * u) {
                    Group {
                        if display.content == .web { PageBar(u: u) } else { FilmBar(u: u) }
                    }
                    .padding(12 * u)
                    .background(Theme.card.opacity(0.95), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5))
                        if display.content == .web, !browser.videoFill { PageRow(u: u) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                        if !copy, space.size.width > 0 { bar.width = width / space.size.width }
                    }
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
            .overlay {
                if let message = bar.message {
                    Group {
                        switch message {
                        case .turnOn3D: Text("Now press the R1 button on the glasses twice for 3D mode")
                        case .pressAgain: Text("Press once more")
                        case .no3D: Text("This site does not allow its video to be turned into 3D")
                        case .turnOff3D: Text("Press the R1 button on the glasses twice to go back to 2D")
                        }
                    }
                    .font(.system(size: 34 * u, weight: .semibold))
                    .padding(.horizontal, 36 * u)
                    .padding(.vertical, 24 * u)
                    .background(Theme.card.opacity(0.95), in: Capsule())
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.18), value: bar.visible)
            .animation(.easeOut(duration: 0.18), value: bar.dockVisible)
            .coordinateSpace(.named("screen"))
            .onChange(of: space.size, initial: true) { _, size in
                if !copy { bar.map.size = size }
            }
        }
        .environment(\.spotMap, copy ? Self.unused : GlassesBar.shared.map)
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

/// Tells the app that the head looks at the middle of the picture now. Only while AirPods follow the head.
private struct LensKey: View {
    @ObservedObject private var lens = LensCentre.shared
    let u: CGFloat

    @ViewBuilder var body: some View {
        if lens.mode == .head {
            BarKey(symbol: "scope", title: "I am looking at the middle", u: u) { LensCentre.shared.centreHere() }
        }
    }
}

/// Three-D on and off, as letters.
private struct ThreeDKey: View {
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared

    /// Frames drawn, and frames in the video itself.
    private var text: String? {
        if display.content == .web { return browser.frameRate.map { "\($0.shown)/\($0.source) fps" } }
        return display.measuredFPS > 0 ? "\(display.measuredFPS) fps" : nil
    }

    @ObservedObject private var model = AppModel.shared
    let u: CGFloat

    @ViewBuilder var body: some View {
        Text(verbatim: "3D")
            .font(.system(size: 25 * u, weight: .heavy))
            .foregroundStyle(model.glassesStereoOutput ? Color.black : .white)
            .frame(width: 70 * u, height: 70 * u)
            .background(model.glassesStereoOutput ? Theme.accent : Theme.raised, in: Circle())
            .clickable(fixed: true, radius: 35 * u) { model.toggle3D() }
            .accessibilityLabel(Text("Turn the video into 3D"))
        if model.glassesStereoOutput {
            HStack(alignment: .bottom, spacing: 5 * u) {
                ForEach(1..<4) { level in
                    Capsule().fill(level <= model.depthLevel ? Theme.accent : Color.white.opacity(0.25))
                        .frame(width: 8 * u, height: CGFloat(12 + level * 8) * u)
                }
            }
            .frame(width: 70 * u, height: 70 * u)
            .background(Theme.raised, in: Circle())
            .clickable(fixed: true, radius: 35 * u) { model.nextDepth() }
            .accessibilityLabel(Text("2D to 3D depth"))
            if let rate = text {
                Text(verbatim: rate)
                    .font(.system(size: 20 * u, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                    .fixedSize()
            }
        }
    }
}

/// The open pages: go to one, close one, or open a new one.
private struct PageRow: View {
    @ObservedObject private var browser = BrowserModel.shared
    let u: CGFloat
    private static let most = 5

    /// The pages around the one on screen, when there are too many for the row.
    private var shown: [BrowserTab] {
        let tabs = browser.state.tabs
        guard tabs.count > Self.most else { return tabs }
        let index = tabs.firstIndex { $0.id == browser.state.selectedID } ?? 0
        let first = min(max(index - Self.most / 2, 0), tabs.count - Self.most)
        return Array(tabs[first..<first + Self.most])
    }

    var body: some View {
        HStack(spacing: 10 * u) {
            if browser.state.tabs.count > 1 {
                key("chevron.left", "Previous page") { browser.turnPage(-1) }
            }
            ForEach(shown) { tab in
                let active = tab.id == browser.state.selectedID
                HStack(spacing: 4 * u) {
                    TabTitle(tab: tab)
                        .font(.system(size: 21 * u, weight: active ? .bold : .medium))
                        .frame(width: 170 * u, height: 58 * u)
                        .padding(.leading, 14 * u)
                        .clickable(fixed: true, grows: false, radius: 29 * u) { browser.select(tab.id) }
                    Image(systemName: "xmark")
                        .font(.system(size: 19 * u, weight: .bold))
                        .frame(width: 54 * u, height: 58 * u)
                        .clickable(fixed: true, grows: false, radius: 27 * u) { browser.closePage(tab.id) }
                        .accessibilityLabel(Text("Close tab"))
                }
                .foregroundStyle(active ? Color.black : .white)
                .background(active ? Theme.accent : Theme.raised, in: Capsule())
            }
            if browser.state.tabs.count > 1 {
                key("chevron.right", "Next page") { browser.turnPage(1) }
            }
            key("plus", "New tab") { GlassesHome.shared.show(.start) }
        }
        .padding(10 * u)
        .background(Theme.card.opacity(0.95), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1.5))
    }

    private func key(_ symbol: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 22 * u, weight: .semibold))
            .frame(width: 58 * u, height: 58 * u)
            .background(Theme.raised, in: Circle())
            .clickable(fixed: true, radius: 29 * u, action)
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
                if bar.video == .none {
                    pageKeys
                    LensKey(u: u)
                } else {
                    videoKeys
                }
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
        ThreeDKey(u: u)
            LensKey(u: u)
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
            ThreeDKey(u: u)
            LensKey(u: u)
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
