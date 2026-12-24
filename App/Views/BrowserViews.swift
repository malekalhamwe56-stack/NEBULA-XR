import NebulaCore
import SwiftUI
import WebKit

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
                RemotePanel().padding(.bottom, 4)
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
            Button {
                display.showWeb = true
                dismiss()
            } label: {
                Image(systemName: "eyeglasses")
            }
            .accessibilityLabel(Text("Show on glasses"))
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

/// The iPhone as a trackpad, keyboard and remote while pages are on the glasses.
struct RemotePanel: View {
    @ObservedObject private var browser = BrowserModel.shared
    @State private var dark = false
    var showsPage = true
    var types = true

    var body: some View {
        VStack(spacing: 12) {
            trackpad
            // Everything else is in the bar at the top of the glasses.
            HStack(spacing: 8) {
                if types { key("keyboard", "Keyboard") { browser.typing.toggle() } }
                if showsPage {
                    key("hand.tap.fill", "Real touch") { browser.beginTouch() }
                    key("pip.enter", "Small floating window") { browser.floatVideo() }
                    key(browser.videoFill ? "arrow.down.right.and.arrow.up.left" : "f.square.fill",
                        "Full-screen video") { browser.videoFill.toggle() }
                }
                key("moon.fill", "Dark trackpad") { dark = true }
            }
        }
        .padding(.horizontal, 16)
        .environment(\.layoutDirection, .leftToRight)
        .fullScreenCover(isPresented: $dark) { DarkTrackpad() }
    }

    private func key(_ symbol: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { KeyFace(symbol: symbol) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(title))
    }

    private var trackpad: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26).fill(Theme.card)
                .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.line))
            Text("One finger moves and taps. Slide on the strip at the right to scroll, or tap its arrows for a whole screen.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.tertiary)
                .padding(.leading, 20)
                .padding(.trailing, 92)
            HStack(spacing: 0) {
                Trackpad()
                ScrollStrip().frame(width: 72)
            }
            KeyCatcher(isActive: $browser.typing).frame(width: 1, height: 1)
        }
        .frame(maxHeight: .infinity)
    }
}

private struct KeyFace: View {
    @Environment(\.isEnabled) private var enabled
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.body.weight(.medium))
            .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.5))
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
    }
}

/// A black iPhone screen that still works as a trackpad.
struct DarkTrackpad: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var browser = BrowserModel.shared

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            HStack(spacing: 0) {
                Trackpad()
                ScrollStrip(faint: true).frame(width: 72)
            }
            .ignoresSafeArea()
            .environment(\.layoutDirection, .leftToRight)
            Button { dismiss() } label: {
                Image(systemName: "sun.max").foregroundStyle(Color(white: 0.32)).padding(28)
            }
            .accessibilityLabel(Text("Show the controls"))
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onChange(of: browser.touch) { _, touch in if touch != nil { dismiss() } }
    }
}

/// The page itself, magnified around the pointer, for one real touch.
struct RealTouchView: View {
    @ObservedObject private var browser = BrowserModel.shared
    let touch: BrowserModel.Touch

    var body: some View {
        VStack(spacing: 16) {
            Text("Tap the button with your finger").font(.headline)
            TouchHost(touch: touch)
                .clipShape(RoundedRectangle(cornerRadius: 26))
                .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.accent, lineWidth: 2))
            Button("Cancel") { browser.endTouch() }.padding(.bottom, 8)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

private struct TouchHost: UIViewRepresentable {
    let touch: BrowserModel.Touch

    func makeUIView(context: Context) -> TouchHostView { TouchHostView(touch: touch) }
    func updateUIView(_ view: TouchHostView, context: Context) {}
}

private final class TouchHostView: UIView, UIGestureRecognizerDelegate {
    private static let magnification: CGFloat = 0.8
    private let touch: BrowserModel.Touch
    private let web = BrowserModel.shared.current

    init(touch: BrowserModel.Touch) {
        self.touch = touch
        super.init(frame: .zero)
        clipsToBounds = true
        backgroundColor = .black
        addSubview(web)
        // Only notices the tap; the page gets it as usual.
        let tap = UITapGestureRecognizer(target: self, action: #selector(touched))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard web.superview === self else { return }
        let scale = Self.magnification
        web.transform = .identity
        web.bounds = CGRect(origin: .zero, size: touch.size)
        web.transform = CGAffineTransform(scaleX: scale, y: scale)
        // The pointer's place comes to the middle, as far as the page reaches.
        func centre(_ point: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat {
            let page = length * scale
            guard page > room else { return room / 2 }
            return min(max(room / 2 - point * scale, room - page), 0) + page / 2
        }
        web.center = CGPoint(x: centre(touch.point.x, touch.size.width, bounds.width),
                             y: centre(touch.point.y, touch.size.height, bounds.height))
    }

    func gestureRecognizer(_ first: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func touched() {
        // Gives the page a moment to react before it goes back.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            BrowserModel.shared.endTouch()
        }
    }
}

/// Keeps a page rolling after the finger lets go, like on the iPhone itself.
@MainActor
final class Glide: NSObject {
    static let shared = Glide()
    private var link: CADisplayLink?
    private var speed: CGFloat = 0   // page points per second
    private static let slowdown: CGFloat = 2.6   // larger stops sooner

    func start(speed: CGFloat) {
        stop()
        // The home screen turns whole pages, so there it does not roll.
        guard abs(speed) > 120, DisplayCoordinator.shared.content == .web else { return }
        self.speed = min(max(speed, -14_000), 14_000)
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Rolls by about this far in all.
    func roll(by distance: CGFloat) {
        guard DisplayCoordinator.shared.content == .web else {
            BrowserModel.shared.scroll(dx: 0, dy: distance)
            return
        }
        start(speed: distance * Self.slowdown * 1.6)
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let time = CGFloat(link.targetTimestamp - link.timestamp)
        BrowserModel.shared.scroll(dx: 0, dy: speed * time)
        speed *= exp(-Self.slowdown * 1.6 * time)
        if abs(speed) < 40 || DisplayCoordinator.shared.content != .web { stop() }
    }
}

/// One finger scrolls here, at the right side of the trackpad. The arrows move a whole screen.
struct ScrollStrip: View {
    var faint = false
    @State private var last: CGFloat?

    var body: some View {
        VStack {
            arrow("chevron.up", "Up one screen", -1)
            Spacer()
            Image(systemName: "arrow.up.and.down").font(.title3).allowsHitTesting(false)
            Spacer()
            arrow("chevron.down", "Down one screen", 1)
        }
        .foregroundStyle(faint ? Color(white: 0.25) : Color.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(faint ? Color.clear : Theme.raised.opacity(0.7), in: RoundedRectangle(cornerRadius: 22))
        .padding(faint ? 0 : 6)
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 4)
            .onChanged { drag in
                Glide.shared.stop()
                let moved = drag.translation.height - (last ?? 0)
                last = drag.translation.height
                // The page follows the finger, as on the iPhone, only further.
                BrowserModel.shared.scroll(dx: 0, dy: -moved * 4)
            }
            .onEnded { drag in
                last = nil
                Glide.shared.start(speed: -drag.velocity.height * 4)
            })
    }

    private func arrow(_ symbol: String, _ title: LocalizedStringKey, _ way: CGFloat) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            Glide.shared.roll(by: way * 850)
        } label: {
            Image(systemName: symbol).font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 72)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }
}

/// Works like a laptop trackpad: one finger moves the pointer, a tap clicks,
/// and two fingers scroll the page.
struct Trackpad: UIViewRepresentable {
    func makeUIView(context: Context) -> PadView {
        let view = PadView()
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
        let touched = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.touched))
        touched.cancelsTouchesInView = false   // only notices it; the page gets the touch
        touched.delegate = coordinator
        touched.isEnabled = false
        view.addGestureRecognizer(touched)
        view.pointerTap = tap
        view.fingerTap = touched
        return view
    }

    func updateUIView(_ view: PadView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private let haptic = UIImpactFeedbackGenerator(style: .light)

        @objc func move(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            Glide.shared.stop()
            let delta = recognizer.translation(in: view)
            recognizer.setTranslation(.zero, in: view)
            BrowserModel.shared.moveCursor(dx: delta.x, dy: delta.y)
        }

        @objc func scroll(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let delta = recognizer.translation(in: view)
            recognizer.setTranslation(.zero, in: view)
            // Natural scrolling: content follows the fingers.
            BrowserModel.shared.scroll(dx: -delta.x * 3.5, dy: -delta.y * 3.5)
            if recognizer.state == .ended { Glide.shared.start(speed: -recognizer.velocity(in: view).y * 3.5) }
        }

        @objc func tap() {
            Glide.shared.stop()
            haptic.impactOccurred()
            BrowserModel.shared.click()
        }

        @objc func touched() {
            haptic.impactOccurred()
            BrowserModel.shared.reached()
        }

        /// The page's own recognisers must not keep the trackpad from working while the page lies in it.
        func gestureRecognizer(_ mine: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            mine.view !== other.view
        }
    }
}

/// The trackpad's surface. While the pointer is on a button that only accepts a finger, the page itself lies
/// in here, unseen, and moves so that this button is under the finger wherever it comes down.
final class PadView: UIView {
    private static weak var latest: PadView?
    static var current: PadView? { latest?.window == nil ? nil : latest }

    weak var pointerTap: UITapGestureRecognizer?
    weak var fingerTap: UITapGestureRecognizer?
    /// The button's place in the page.
    var target = CGPoint.zero
    private var size = CGSize.zero
    private var web: WKWebView?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { Self.latest = self } else if web != nil { BrowserModel.shared.endReach() }
    }

    func lend(_ web: WKWebView, size: CGSize, target: CGPoint) {
        self.web = web
        self.size = size
        self.target = target
        clipsToBounds = true
        web.scrollView.isScrollEnabled = false
        web.alpha = 0.02   // views below 0.01 get no touches
        insertSubview(web, at: 0)
        web.transform = .identity
        web.bounds = CGRect(origin: .zero, size: size)
        bring(to: CGPoint(x: bounds.midX, y: bounds.midY))
        pointerTap?.isEnabled = false
        fingerTap?.isEnabled = true
    }

    static func giveBack() {
        guard let pad = latest, let web = pad.web else { return }
        pad.web = nil
        web.alpha = 1
        web.scrollView.isScrollEnabled = true
        pad.pointerTap?.isEnabled = true
        pad.fingerTap?.isEnabled = false
    }

    private func bring(to point: CGPoint) {
        web?.center = CGPoint(x: point.x - target.x + size.width / 2, y: point.y - target.y + size.height / 2)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let web, web.superview === self, bounds.contains(point) else { return super.hitTest(point, with: event) }
        // Not while a finger is already down, or its touch would slide over the page.
        if !(event?.allTouches ?? []).contains(where: { $0.phase == .moved || $0.phase == .stationary }) { bring(to: point) }
        return web.hitTest(web.convert(point, from: self), with: event) ?? self
    }
}

/// Opens the iPhone's keyboard and sends each key to the page on the glasses.
struct KeyCatcher: UIViewRepresentable {
    @Binding var isActive: Bool

    func makeUIView(context: Context) -> KeyCatcherView {
        let view = KeyCatcherView()
        view.closed = { isActive = false }
        return view
    }

    func updateUIView(_ view: KeyCatcherView, context: Context) {
        let wanted = isActive
        DispatchQueue.main.async {
            if wanted, !view.isFirstResponder { view.becomeFirstResponder() }
            if !wanted, view.isFirstResponder { view.resignFirstResponder() }
        }
    }
}

final class KeyCatcherView: UIView, UIKeyInput {
    var closed: (() -> Void)?
    var hasText: Bool { true }
    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none

    override var canBecomeFirstResponder: Bool { true }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        let done = super.resignFirstResponder()
        if done { closed?() }
        return done
    }

    func insertText(_ text: String) {
        text == "\n" ? BrowserModel.shared.enter() : BrowserModel.shared.type(text)
    }

    func deleteBackward() { BrowserModel.shared.backspace() }
}

/// Only settings that really change what the browser shows.
struct BrowserSettingsSheet: View {
    enum Page: Hashable { case quick, picture, grade }

    @Environment(\.dismiss) private var dismiss
    @State private var page = Page.quick

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Settings", selection: $page) {
                    Text("Browser").tag(Page.quick)
                    Text("Picture").tag(Page.picture)
                    Text("Colour grading").tag(Page.grade)
                }
                .pickerStyle(.segmented)
                Button("Done") { dismiss() }.fontWeight(.semibold)
            }
            .padding()
            switch page {
            case .quick: NavigationStack { BrowserQuickSettings() }
            case .picture: EnhanceView()
            case .grade: NavigationStack { GradeView() }
            }
        }
        .background(Theme.background)
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

/// Says what is really happening to the picture, from the page or the renderer itself.
struct PictureStatus: View {
    @ObservedObject private var browser = BrowserModel.shared

    var body: some View {
        switch browser.videoStatus.mode {
        case .none: Label("No video on this page", systemImage: "play.slash").foregroundStyle(.secondary)
        case .off: Label("Enhancement is off", systemImage: "circle").foregroundStyle(.secondary)
        case .protected: Label("Protected video: it cannot be enhanced", systemImage: "lock.fill").foregroundStyle(.secondary)
        case .css:
            Label("This site does not let its frames be read: colours only", systemImage: "exclamationmark.circle")
                .foregroundStyle(.secondary)
        case .gpu:
            VStack(alignment: .leading, spacing: 4) {
                Label("Enhanced on the GPU, every frame", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                Text(verbatim: "\(browser.videoStatus.from) → \(browser.videoStatus.to)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
        }
    }
}

struct SuperResolutionControls: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        Toggle("Super resolution", isOn: $model.superResolution)
        if model.superResolution {
            VStack(alignment: .leading) {
                Text("Detail strength")
                Slider(value: $model.detail, in: 0...1).environment(\.layoutDirection, .leftToRight)
            }
        }
        Toggle("Compare: original on one half", isOn: Binding(
            get: { model.compare == .vertical }, set: { model.compare = $0 ? .vertical : .off }))
    }
}

private struct BrowserQuickSettings: View {
    @ObservedObject private var browser = BrowserModel.shared
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared

    private func slider(_ title: LocalizedStringKey, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: "\(Int((value.wrappedValue * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range).environment(\.layoutDirection, .leftToRight)
        }
    }

    var body: some View {
        List {
            Section("Video quality") {
                PictureStatus()
                Toggle("Enhance web videos", isOn: $browser.lookOnWeb)
                if browser.lookOnWeb {
                    Toggle("Enhancement", isOn: $model.enhancementOn)
                    SuperResolutionControls()
                }
            }
            Section("Page") {
                slider("Page size", $browser.zoom, 0.5...2)
                slider("Screen size", $model.screen.size, 0.3...1)
                slider("Dim", $browser.dim, 0...0.8)
                Toggle("Desktop site", isOn: $browser.desktopSite)
                Toggle("Block ads and trackers", isOn: $browser.blockAds)
            }
            Section {
                PageCorrectionToggle()
                LensPresetPicker()
                BlueEdgePicker()
                NavigationLink { LensFitView() } label: { Label("Adjust the lens edges", systemImage: "eyeglasses") }
            } header: {
                Text("Lens edges")
            }
            Section("Pointer") {
                Picker("Shape", selection: $browser.pointerStyle) {
                    Text("Arrow").tag(BrowserModel.PointerStyle.arrow)
                    Text("Dot").tag(BrowserModel.PointerStyle.dot)
                }
                .pickerStyle(.segmented)
                slider("Pointer size", $browser.pointerSize, 0.5...2)
                slider("Pointer speed", $browser.pointerSpeed, 0.5...4)
            }
            Section {
                TextField("Text to show on the glasses", text: $display.note, axis: .vertical).lineLimit(2...6)
                if !display.note.isEmpty { Button("Clear the text") { display.note = "" } }
            } header: {
                Text("Prompter")
            }
        }
        .nebulaList()
        .toolbar(.hidden, for: .navigationBar)
    }
}
