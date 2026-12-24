import NebulaCore
import SwiftUI

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

/// The app grid. While something is on the glasses, the same screen becomes the trackpad.
struct HomeView: View {
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @ObservedObject private var player = PlayerEngine.shared
    @ObservedObject private var away = AwayMode.shared
    @State private var showingBrowser = false
    @State private var showingApps = false

    /// Everything we draw on the glasses is worked with the pointer.
    private var onGlasses: Bool { display.content != .mirror && display.content != .pattern }

    var body: some View {
        VStack(spacing: 14) {
            header
            if away.isOn || (player.video != nil && (display.content == .enhanced || display.content == .system)) { FilmPanel() }
            if onGlasses {
                if display.content == .web || display.content == .home { AddressBar { text in
                    if display.content == .web { browser.load(text) } else if let url = AddressResolver.resolve(text) { visit(url) }
                }
                .padding(.horizontal, 16) }
                if display.content == .web { WindowStrip() }
                RemotePanel(showsPage: display.content == .web, types: display.content == .web || display.content == .home)
            } else {
                AppGrid(open: visit)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, onGlasses ? 10 : 0)
        .background(Theme.background)
        .overlay { if let touch = browser.touch { RealTouchView(touch: touch) } }
        .fullScreenCover(isPresented: $showingBrowser) { BrowserView() }
        .sheet(isPresented: $showingApps) {
            AppGrid { url in
                showingApps = false
                visit(url)
            }
            .padding(.top, 24)
            .background(Theme.background)
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: Binding(get: { browser.showingSettings && !showingBrowser },
                                    set: { browser.showingSettings = $0 })) { BrowserSettingsSheet() }
    }

    private func visit(_ url: URL?) {
        if let url { browser.open(url, inNewTab: true) }
        if display.info != nil { display.showWeb = true } else { showingBrowser = true }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "NEBULA").font(.title2.weight(.heavy)).tracking(3)
                HStack(spacing: 6) {
                    Circle().fill(display.info == nil ? Color.secondary : Theme.accent).frame(width: 7, height: 7)
                    if display.info == nil {
                        Text("Glasses not connected")
                    } else {
                        Text(L(display.content.title))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if onGlasses {
                round("square.grid.2x2.fill", "Apps") { showingApps = true }
            }
            if display.content == .web {
                // Pages move to the iPhone for signing in; the glasses mirror it meanwhile.
                round("hand.tap.fill", "Touch the page on the iPhone") {
                    display.showWeb = false
                    display.mirrorPhone = true
                    showingBrowser = true
                }
                round("slider.horizontal.3", "Settings") { browser.showingSettings = true }
            }
            if display.info != nil, display.content != .home, !away.isOn {
                round("house.fill", "Home screen on the glasses") { display.showHome = true }
            }
        }
        .padding(.horizontal, 20)
    }

    private func round(_ symbol: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(width: 42, height: 42)
                .background(Theme.raised, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }
}

struct AddressBar: View {
    @State private var text = ""
    let go: (String) -> Void

    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search or enter a website", text: $text)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit {
                    guard !text.isEmpty else { return }
                    go(text)
                    text = ""
                }
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line))
    }
}

/// The open pages; tap one to make it active, or close it.
struct WindowStrip: View {
    @ObservedObject private var browser = BrowserModel.shared

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(browser.state.tabs) { tab in
                    let active = tab.id == browser.state.selectedID
                    HStack(spacing: 2) {
                        Button { browser.select(tab.id) } label: { TabTitle(tab: tab).frame(maxWidth: 130) }
                        Button { browser.close(tab.id) } label: { Image(systemName: "xmark").font(.caption2.bold()).padding(8) }
                            .accessibilityLabel(Text("Close tab"))
                    }
                    .font(.footnote.weight(active ? .semibold : .regular))
                    .foregroundStyle(active ? Color.black : Color.primary)
                    .padding(.leading, 12)
                    .background(active ? Theme.accent : Theme.raised, in: Capsule())
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
        }
    }
}

struct AppGrid: View {
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var shelf = AppShelf.shared
    @State private var adding = false
    @State private var name = ""
    @State private var address = ""
    /// Nil opens the pages that are already there.
    let open: (URL?) -> Void

    private let columns = [GridItem(.adaptive(minimum: 74), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                AddressBar { if let url = AddressResolver.resolve($0) { open(url) } }
                if browser.state.tabs.contains(where: { $0.url != nil }) { resume }
                section("Apps") {
                    ForEach(shelf.apps) { app in
                        Button { open(app.url) } label: { tile(AppIcon(app: app, size: 64)) { Text(verbatim: app.name) } }
                            .contextMenu { Button("Remove", role: .destructive) { shelf.remove(app) } }
                    }
                    Button {
                        name = ""
                        address = ""
                        adding = true
                    } label: {
                        tile(symbol("plus", Theme.accent)) { Text("Add") }
                    }
                }
                if shelf.hasHidden {
                    Button("Bring back the removed apps") { shelf.restoreBuiltIn() }.font(.footnote)
                }
                if !browser.state.bookmarks.isEmpty {
                    section("Favorites") {
                        ForEach(browser.state.bookmarks) { page in
                            Button { open(page.url) } label: {
                                tile(symbol("star.fill", .white)) {
                                    Text(verbatim: page.title.isEmpty ? page.url.host ?? "" : page.title)
                                }
                            }
                            .contextMenu { Button("Delete", role: .destructive) { browser.removeBookmark(page) } }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .alert("Add an app or website", isPresented: $adding) {
            TextField("Website address", text: $address).keyboardType(.URL).textInputAutocapitalization(.never)
            TextField("Name (optional)", text: $name)
            Button("Add") { shelf.add(name: name, address: address) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var resume: some View {
        Button { open(nil) } label: {
            HStack {
                Image(systemName: "macwindow.on.rectangle").foregroundStyle(Theme.accent)
                Text("Resume session").fontWeight(.medium)
                Spacer()
                Text(verbatim: "\(browser.state.tabs.count)").monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.headline)
            LazyVGrid(columns: columns, spacing: 18, content: content).buttonStyle(.plain)
        }
    }

    private func symbol(_ name: String, _ colour: Color) -> some View {
        Image(systemName: name)
            .font(.title2)
            .foregroundStyle(colour)
            .frame(width: 64, height: 64)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 19))
    }

    private func tile<Icon: View, Title: View>(_ icon: Icon, @ViewBuilder title: () -> Title) -> some View {
        VStack(spacing: 7) {
            icon.overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.1)))
            title().font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}

struct WorkspacesView: View {
    @ObservedObject private var browser = BrowserModel.shared
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        List {
            Section {
                ForEach(browser.state.workspaces) { workspace in
                    Button {
                        browser.openWorkspace(workspace.id)
                        if DisplayCoordinator.shared.info != nil { DisplayCoordinator.shared.showWeb = true }
                        AppModel.shared.tab = .home
                    } label: {
                        LabeledContent { Text(verbatim: "\(workspace.pages.count)") } label: { Text(verbatim: workspace.name) }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { browser.deleteWorkspace(workspace.id) }
                    }
                }
                Button("Save open tabs as a workspace") {
                    name = ""
                    naming = true
                }
                .disabled(browser.state.tabs.allSatisfy { $0.url == nil })
            }
            Section {
                NavigationLink("History") {
                    HistoryView { url in
                        browser.open(url, inNewTab: true)
                        AppModel.shared.tab = .home
                    }
                }
            }
        }
        .nebulaList()
        .navigationTitle("Workspaces")
        .alert("Name the workspace", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { browser.saveWorkspace(named: name) }
            Button("Cancel", role: .cancel) {}
        }
    }
}
