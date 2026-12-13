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
struct RemotePanel: View {
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var model = AppModel.shared
    @State private var lastDrag = CGSize.zero

    var body: some View {
        VStack(spacing: 8) {
            trackpad
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 24) {
                        Button { browser.scroll(by: -0.6) } label: { Image(systemName: "arrow.up") }
                        Button { browser.scroll(by: 0.6) } label: { Image(systemName: "arrow.down") }
                        Button { browser.skip(-10) } label: { Image(systemName: "gobackward.10") }
                        Button { browser.playPause() } label: { Image(systemName: "playpause.fill") }
                        Button { browser.skip(10) } label: { Image(systemName: "goforward.10") }
                        Button { browser.toggleMute() } label: { Image(systemName: "speaker.slash") }
                    }
                    .font(.title3)
                    .environment(\.layoutDirection, .leftToRight)

                    Picker("Layout", selection: Binding(
                        get: { browser.state.layout }, set: { browser.setLayout($0) })) {
                        Image(systemName: "rectangle").tag(PaneLayout.single)
                        Image(systemName: "rectangle.split.2x1").tag(PaneLayout.columns)
                        Image(systemName: "rectangle.split.3x1").tag(PaneLayout.mainAndSide)
                        Image(systemName: "rectangle.split.2x2").tag(PaneLayout.grid)
                    }
                    .pickerStyle(.segmented)

                    Picker("Active tab", selection: Binding(
                        get: { browser.state.selectedID }, set: { browser.select($0) })) {
                        ForEach(browser.state.tabs) { tab in TabTitle(tab: tab).tag(tab.id) }
                    }

                    LabeledContent("Screen size") { Slider(value: $model.screen.size, in: 0.3...1) }
                    LabeledContent("Page zoom") { Slider(value: $browser.zoom, in: 0.5...2) }
                    LabeledContent("Dim") { Slider(value: $browser.dim, in: 0...0.8) }
                    LabeledContent("Volume") { SystemVolume().frame(height: 30) }
                }
                .padding()
            }
        }
    }

    private var trackpad: some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: 16)
                .fill(Theme.card)
                .overlay(Text("Drag to move the pointer, tap to click").foregroundStyle(.secondary))
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        browser.moveCursor(
                            dx: (value.translation.width - lastDrag.width) / geometry.size.width,
                            dy: (value.translation.height - lastDrag.height) / geometry.size.height)
                        lastDrag = value.translation
                    }
                    .onEnded { value in
                        if abs(value.translation.width) + abs(value.translation.height) < 8 { browser.click() }
                        lastDrag = .zero
                    })
        }
        .frame(height: 230)
        .padding(.horizontal)
        .environment(\.layoutDirection, .leftToRight)
    }
}
