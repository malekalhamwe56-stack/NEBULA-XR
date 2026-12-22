import MediaPlayer
import NebulaCore
import SwiftUI
import WebKit

/// The streaming hub dashboard.
struct StreamingView: View {
    @ObservedObject private var browser = BrowserModel.shared
    @State private var address = ""
    @State private var showingBrowser = false
    @State private var namingWorkspace = false
    @State private var workspaceName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Search or enter a website", text: $address)
                        .keyboardType(.webSearch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            browser.load(address)
                            address = ""
                            showingBrowser = true
                        }
                    Button { showingBrowser = true } label: {
                        Label("Resume session", systemImage: "arrow.clockwise")
                    }
                }
                servicesSection
                recentSection
                favoritesSection
                tabsSection
                workspacesSection
            }
            .nebulaList()
            .navigationTitle("Streaming")
        }
        .fullScreenCover(isPresented: $showingBrowser) { BrowserView() }
        .alert("Name the workspace", isPresented: $namingWorkspace) {
            TextField("Name", text: $workspaceName)
            Button("Save") { browser.saveWorkspace(named: workspaceName) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func visit(_ url: URL) {
        browser.open(url, inNewTab: true)
        showingBrowser = true
    }

    private var servicesSection: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 10) {
                ForEach(StreamingService.builtIn) { service in
                    Button { visit(service.url) } label: {
                        Text(verbatim: service.name)
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.violet.opacity(0.5)))
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            Text("Services")
        } footer: {
            Text("Netflix, Disney+ and Prime Video may refuse to play in an in-app browser. Use their own apps; the glasses mirror them.")
        }
    }

    @ViewBuilder private var recentSection: some View {
        let recent = browser.state.recentServices()
        if !recent.isEmpty {
            Section("Recently visited") {
                ForEach(recent) { service in
                    Button { visit(service.url) } label: { Text(verbatim: service.name) }
                }
            }
        }
    }

    @ViewBuilder private var favoritesSection: some View {
        if !browser.state.bookmarks.isEmpty {
            Section("Favorites") {
                ForEach(browser.state.bookmarks) { page in
                    Button { visit(page.url) } label: {
                        Text(verbatim: page.title.isEmpty ? page.url.absoluteString : page.title).lineLimit(1)
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { browser.removeBookmark(page) }
                    }
                }
            }
        }
        if !browser.state.history.isEmpty {
            Section {
                NavigationLink("History") { HistoryView(open: visit) }
            }
        }
    }

    private var tabsSection: some View {
        Section("Open tabs") {
            ForEach(browser.state.tabs) { tab in
                Button {
                    browser.select(tab.id)
                    showingBrowser = true
                } label: {
                    TabTitle(tab: tab)
                }
                .swipeActions {
                    Button("Close", role: .destructive) { browser.close(tab.id) }
                }
            }
        }
    }

    private var workspacesSection: some View {
        Section("Cinema workspaces") {
            ForEach(browser.state.workspaces) { workspace in
                Button {
                    browser.openWorkspace(workspace.id)
                    showingBrowser = true
                } label: {
                    Text(verbatim: workspace.name)
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { browser.deleteWorkspace(workspace.id) }
                }
            }
            Button("Save open tabs as a workspace") {
                workspaceName = ""
                namingWorkspace = true
            }
            .disabled(browser.state.tabs.allSatisfy { $0.url == nil })
        }
    }
}

struct HistoryView: View {
    @ObservedObject private var browser = BrowserModel.shared
    let open: (URL) -> Void

    var body: some View {
        List(browser.state.history) { page in
            Button { open(page.url) } label: {
                VStack(alignment: .leading) {
                    Text(verbatim: page.title).lineLimit(1)
                    Text(verbatim: page.url.host ?? "").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .nebulaList()
        .navigationTitle("History")
    }
}

struct TabTitle: View {
    let tab: BrowserTab

    var body: some View {
        if !tab.title.isEmpty {
            Text(verbatim: tab.title).lineLimit(1)
        } else if let host = tab.url?.host {
            Text(verbatim: host).lineLimit(1)
        } else {
            Text("New tab")
        }
    }
}

struct WebContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ container: UIView, context: Context) {
        guard webView.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        webView.pageZoom = 1
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(webView)
    }
}

struct SystemVolume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView { MPVolumeView() }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

struct BrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @State private var address = ""
    @State private var immersive = false

    private var currentURL: URL? { browser.state.selected.url }

    var body: some View {
        VStack(spacing: 0) {
            if !immersive {
                topBar
                protectedHint
            }
            if display.content == .web {
                RemotePanel()
            } else if browser.state.selected.url == nil {
                Spacer()
                Text("Enter an address above to begin").foregroundStyle(.secondary)
                Spacer()
            } else {
                WebContainer(webView: browser.current)
            }
            if !immersive { bottomBar }
        }
        .background(Theme.background)
        .overlay(alignment: .topTrailing) {
            if immersive {
                Button { immersive = false } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .padding()
            }
        }
        .sheet(isPresented: $browser.showingSettings) { BrowserSettingsSheet() }
        .statusBarHidden(immersive)
        .persistentSystemOverlays(immersive ? .hidden : .automatic)
        .onAppear { address = currentURL?.absoluteString ?? "" }
        .onChange(of: currentURL) { _, url in address = url?.absoluteString ?? "" }
        .alert("This page wants to open another app", isPresented: Binding(
            get: { browser.pendingExternalURL != nil },
            set: { if !$0 { browser.pendingExternalURL = nil } })) {
            Button("Open") {
                if let url = browser.pendingExternalURL { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "chevron.down") }
            TextField("Search or enter a website", text: $address)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { browser.load(address) }
                .environment(\.layoutDirection, .leftToRight)
            Button { browser.toggleBookmark() } label: {
                Image(systemName: browser.state.isBookmarked(currentURL) ? "star.fill" : "star")
            }
            .disabled(currentURL == nil)
        }
        .padding(8)
    }

    @ViewBuilder private var protectedHint: some View {
        if let url = currentURL,
           StreamingService.builtIn.contains(where: { $0.usesDRM && $0.matches(url) }) {
            HStack {
                Text("This service may not play here.").font(.footnote)
                Spacer()
                Button("Open its app") { browser.openOutside(url) }.font(.footnote.bold())
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }

    private var bottomBar: some View {
        HStack {
            Button { browser.goBack() } label: { Image(systemName: "chevron.backward") }
                .disabled(!browser.canGoBack)
            Spacer()
            Button { browser.goForward() } label: { Image(systemName: "chevron.forward") }
                .disabled(!browser.canGoForward)
            Spacer()
            Button { browser.reload() } label: {
                Image(systemName: browser.isLoading ? "hourglass" : "arrow.clockwise")
            }
            Spacer()
            Menu {
                ForEach(browser.state.tabs) { tab in
                    Button { browser.select(tab.id) } label: { TabTitle(tab: tab) }
                }
                Divider()
                Button("New tab") { browser.newTab() }
                Button("Close tab", role: .destructive) { browser.close(browser.state.selectedID) }
            } label: {
                Label {
                    Text(verbatim: "\(browser.state.tabs.count)")
                } icon: {
                    Image(systemName: "square.on.square")
                }
            }
            Spacer()
            Button { immersive = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
            Spacer()
            Button { browser.showingSettings = true } label: { Image(systemName: "slider.horizontal.3") }
            Spacer()
            Button { display.showWeb.toggle() } label: {
                Image(systemName: display.showWeb ? "eyeglasses.slash" : "eyeglasses")
            }
            .disabled(display.info == nil)
            Spacer()
            Menu {
                Toggle("Desktop site", isOn: $browser.desktopSite)
                if let url = currentURL {
                    Button("Open outside NEBULA") { browser.openOutside(url) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// The iPhone becomes a trackpad and remote while pages are on the glasses.
/// Buttons sit at the top; the trackpad takes all the space below them.
struct RemotePanel: View {
    @ObservedObject private var browser = BrowserModel.shared
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button { browser.scroll(by: -0.6) } label: { Image(systemName: "arrow.up") }
                Spacer()
                Button { browser.scroll(by: 0.6) } label: { Image(systemName: "arrow.down") }
                Spacer()
                Button { browser.skip(-10) } label: { Image(systemName: "gobackward.10") }
                Spacer()
                Button { browser.playPause() } label: { Image(systemName: "playpause.fill") }
                Spacer()
                Button { browser.skip(10) } label: { Image(systemName: "goforward.10") }
                Spacer()
                Button { browser.toggleMute() } label: { Image(systemName: "speaker.slash") }
                Spacer()
                Button { browser.zoomBy(-0.1) } label: { Image(systemName: "minus.magnifyingglass") }
                    .accessibilityLabel(Text("Zoom out"))
                Spacer()
                Button { browser.zoomBy(0.1) } label: { Image(systemName: "plus.magnifyingglass") }
                    .accessibilityLabel(Text("Zoom in"))
                Spacer()
                Button { browser.videoFill.toggle() } label: {
                    Image(systemName: browser.videoFill ? "arrow.down.right.and.arrow.up.left.rectangle"
                                                       : "arrow.up.left.and.arrow.down.right.rectangle")
                }
                .accessibilityLabel(Text("Full-screen video"))
            }
            .font(.title3)
            .padding(.horizontal, 20)
            .environment(\.layoutDirection, .leftToRight)

            HStack {
                Picker("Layout", selection: Binding(
                    get: { browser.state.layout }, set: { browser.setLayout($0) })) {
                    Image(systemName: "rectangle").tag(PaneLayout.single)
                    Image(systemName: "rectangle.split.2x1").tag(PaneLayout.columns)
                    Image(systemName: "rectangle.split.3x1").tag(PaneLayout.mainAndSide)
                    Image(systemName: "rectangle.split.2x2").tag(PaneLayout.grid)
                }
                .pickerStyle(.segmented)
                if browser.state.tabs.count > 1 {
                    Menu {
                        ForEach(browser.state.tabs) { tab in
                            Button { browser.select(tab.id) } label: { TabTitle(tab: tab) }
                        }
                    } label: {
                        Image(systemName: "square.on.square")
                    }
                }
            }
            .padding(.horizontal)

            trackpad
        }
        .padding(.top, 4)
    }

    private var trackpad: some View {
        Trackpad()
            .overlay(Text("One finger moves and taps, two fingers scroll")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding()
                .allowsHitTesting(false))
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 8)
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// Works like a laptop trackpad: one finger moves the pointer, a tap clicks,
/// and two fingers scroll the page.
struct Trackpad: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        let coordinator = context.coordinator

        let move = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.move(_:)))
        move.maximumNumberOfTouches = 1
        let scroll = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.scroll(_:)))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tap))
        for recognizer in [move, scroll, tap] as [UIGestureRecognizer] {
            recognizer.delegate = coordinator
            view.addGestureRecognizer(recognizer)
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        @objc func move(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let delta = recognizer.translation(in: view)
            recognizer.setTranslation(.zero, in: view)
            // The pad maps straight onto the page, as in the first version.
            BrowserModel.shared.moveCursor(dx: delta.x / max(view.bounds.width, 1),
                                           dy: delta.y / max(view.bounds.height, 1))
        }

        @objc func scroll(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let delta = recognizer.translation(in: view)
            recognizer.setTranslation(.zero, in: view)
            // Natural scrolling: content follows the fingers.
            BrowserModel.shared.scroll(dx: -delta.x * 2.5, dy: -delta.y * 2.5)
        }

        @objc func tap() {
            BrowserModel.shared.click()
        }

    }
}

/// Every setting of the app, reachable without leaving the browser.
struct BrowserSettingsSheet: View {
    enum Page: Hashable { case quick, picture, grade, screen, theatre, sound }

    @State private var page = Page.quick

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                Picker("Settings", selection: $page) {
                    Text("Browser").tag(Page.quick)
                    Text("Picture").tag(Page.picture)
                    Text("Colour grading").tag(Page.grade)
                    Text("Screen").tag(Page.screen)
                    Text("Theatre and 360°").tag(Page.theatre)
                    Text("Sound").tag(Page.sound)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }
            .padding(.vertical, 8)
            switch page {
            case .quick: NavigationStack { BrowserQuickSettings() }
            case .picture: EnhanceView()
            case .grade: NavigationStack { GradeView() }
            case .screen: NavigationStack { StudioView() }
            case .theatre: NavigationStack { TheatreView() }
            case .sound: NavigationStack { SoundView() }
            }
        }
        .background(Theme.background)
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

private struct BrowserQuickSettings: View {
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var model = AppModel.shared

    private var unsupported: [AdjustmentKey] {
        guard browser.fullColour else { return WebLook.unsupported(model.adjustments) }
        return WebLook.notInBrowser.filter { model.adjustments[$0] != $0.neutral }
    }

    var body: some View {
        List {
            Section {
                Toggle("Apply picture settings to web videos", isOn: $browser.lookOnWeb)
                Toggle("Enhancement", isOn: $model.enhancementOn)
                Toggle("Full colour control", isOn: $browser.fullColour)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(model.profiles.all) { profile in
                            Button { model.apply(profile) } label: {
                                ProfileName(profile: profile)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(model.activeProfileID == profile.id ? Theme.violet.opacity(0.5) : Theme.card,
                                                in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } header: {
                Text("Picture")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Full colour control applies tone, curves, colour wheels, white balance, colour and sharpness to web videos; it uses more battery. Off, only brightness, contrast, colour, hue and warmth are applied. Protected videos such as Netflix are left untouched.")
                    if !unsupported.isEmpty {
                        Text(verbatim: String(localized: "Not applied in web pages:") + " "
                             + unsupported.map { String(localized: String.LocalizationValue($0.title)) }.joined(separator: "، "))
                    }
                    if model.lutName != nil || !(model.grade.bands.allSatisfy { $0 == ColorGrade.Band() }) {
                        Text("LUT files and hue bands are applied only to videos in your library.")
                    }
                }
            }
            Section("Screen") {
                Toggle("Full-screen video", isOn: $browser.videoFill)
                VStack(alignment: .leading) {
                    Text("Screen size")
                    Slider(value: $model.screen.size, in: 0.3...1)
                }
                HStack {
                    Text("Page zoom")
                    Spacer()
                    Button { browser.zoomBy(-0.1) } label: { Image(systemName: "minus.magnifyingglass") }
                    Text(verbatim: "\(Int((browser.zoom * 100).rounded()))%").monospacedDigit().frame(minWidth: 56)
                    Button { browser.zoomBy(0.1) } label: { Image(systemName: "plus.magnifyingglass") }
                }
                .buttonStyle(.borderless)
                VStack(alignment: .leading) {
                    Text("Dim")
                    Slider(value: $browser.dim, in: 0...0.8)
                }
                Toggle("Desktop site", isOn: $browser.desktopSite)
            }
        }
        .nebulaList()
        .navigationTitle("Browser")
        .navigationBarTitleDisplayMode(.inline)
    }
}
