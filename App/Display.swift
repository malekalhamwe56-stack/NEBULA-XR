import AVFoundation
import Combine
import MetalKit
import NebulaCore
import SwiftUI
import UIKit
import WebKit

/// What iOS reports about the connected display. It does not identify the brand.
struct DisplayInfo: Equatable {
    var width: Int
    var height: Int
    var maximumFPS: Int

    @MainActor
    init(screen: UIScreen) {
        let size = screen.currentMode?.size
            ?? CGSize(width: screen.bounds.width * screen.nativeScale,
                      height: screen.bounds.height * screen.nativeScale)
        width = Int(size.width)
        height = Int(size.height)
        maximumFPS = screen.maximumFramesPerSecond
    }
}

enum GlassesContent: Equatable {
    case mirror, enhanced, system, web, pattern, home

    var title: String {
        switch self {
        case .mirror: return "iPhone mirror"
        case .enhanced: return "Enhanced video"
        case .system: return "System video"
        case .web: return "Web pages"
        case .pattern: return "Test pattern"
        case .home: return "Home screen"
        }
    }
}

/// Decides what the connected display shows. With no window of our own, iOS mirrors the iPhone.
@MainActor
final class DisplayCoordinator: ObservableObject {
    static let shared = DisplayCoordinator()

    @Published private(set) var info: DisplayInfo?
    @Published private(set) var measuredFPS = 0
    @Published private(set) var content = GlassesContent.mirror
    @Published var showVideo = true { didSet { refresh() } }
    @Published var showWeb = false {
        didSet {
            if showWeb { leaveHome() }
            refresh()
        }
    }
    /// Our own home screen in front of the open page or video. It also shows when nothing is open.
    @Published var showHome = false {
        didSet {
            if showHome { mirrorPhone = false }
            refresh()
        }
    }
    /// The iPhone's own screen in place of the home screen.
    @Published var mirrorPhone = false { didSet { refresh() } }

    func leaveHome() {
        if showHome { showHome = false }
        if mirrorPhone { mirrorPhone = false }
    }

    /// Text held up on the glasses while web pages are shown.
    @Published var note = "" { didSet { relayout() } }

    /// Changing the glasses between 2D and 3D can look like unplugging them. The page comes back after it.
    private var before: (time: Date, fill: Bool, stereo: Bool)?

    private var settingsWatch: AnyCancellable?
    private var barWatch: AnyCancellable?
    private weak var scene: UIWindowScene?
    private var window: UIWindow?
    private var controller: ExternalViewController?

    private init() {
        NotificationCenter.default.addObserver(forName: UIScreen.modeDidChangeNotification,
                                               object: nil, queue: .main) { _ in
            Task { @MainActor in
                DisplayCoordinator.shared.updateInfo()
                DisplayCoordinator.shared.relayout()
            }
        }
    }

    func attach(_ scene: UIWindowScene) {
        self.scene = scene
        // Compensation would rescale the picture and blur 1:1 pixels.
        scene.screen.overscanCompensation = UIScreen.OverscanCompensation.none
        updateInfo()
        // A changed colour setting can be the first or the last reason to correct whole pages.
        settingsWatch = settingsWatch ?? AppModel.shared.objectWillChange
            .throttle(for: .milliseconds(150), scheduler: RunLoop.main, latest: true)
            .sink { [weak self] _ in Task { @MainActor in self?.relayout() } }
        // The bars get their own correction while they are shown.
        barWatch = barWatch ?? GlassesBar.shared.objectWillChange
            .sink { [weak self] _ in Task { @MainActor in self?.controller?.layoutBars() } }
        let kept = before
        before = nil
        refresh()
        if let kept, Date().timeIntervalSince(kept.time) < 20 {
            showWeb = true
            if kept.fill { BrowserModel.shared.videoFill = true }
            if kept.stereo { AppModel.shared.glassesStereoOutput = true }
        }
    }

    func detach(_ scene: UIWindowScene) {
        guard scene === self.scene else { return }
        self.scene = nil
        if AwayMode.shared.isOn {
            // We gave the display up ourselves; the glasses are still there.
            window?.isHidden = true
            window = nil
            controller = nil
            return
        }
        before = content == .web
            ? (time: Date(), fill: BrowserModel.shared.videoFill, stereo: AppModel.shared.glassesStereoOutput) : nil
        info = nil
        showWeb = false
        leaveHome()
        refresh()
    }

    /// The scene comes back by itself if the glasses are still connected.
    func awayEnded() {
        if scene == nil {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                guard self.scene == nil, !AwayMode.shared.isOn else { return }
                self.info = nil
                self.showWeb = false
                self.refresh()
            }
        }
        refresh()
    }

    func updateInfo() {
        guard let screen = scene?.screen else { return }
        // In 3D mode the glasses ask for a picture twice as wide; iOS does not always choose it by itself.
        if AppModel.shared.glassesStereoOutput, let wanted = screen.preferredMode,
           wanted.size.width > wanted.size.height * 2.4, screen.currentMode?.size != wanted.size {
            screen.currentMode = wanted
        }
        let next = DisplayInfo(screen: screen)
        if next != info { info = next }
    }

    func report(framesPerSecond: Int) {
        if framesPerSecond != measuredFPS { measuredFPS = framesPerSecond }
    }

    func refresh() {
        var wanted = GlassesContent.mirror
        if scene != nil {
            let model = AppModel.shared
            let player = PlayerEngine.shared
            if AwayMode.shared.isOn {
                wanted = .mirror   // iOS puts the film over the mirrored picture
            } else if model.testPattern != 0 {
                wanted = .pattern
            } else if mirrorPhone {
                wanted = .mirror
            } else if showHome {
                wanted = .home
            } else if showWeb {
                wanted = .web
            } else if showVideo, player.video != nil {
                wanted = model.needsRenderer && !player.isProtected ? .enhanced : .system
            } else {
                wanted = .home
            }
        }
        if wanted != content {
            content = wanted
            measuredFPS = 0
        }
        BrowserModel.shared.setOnGlasses(content == .web)

        guard let scene, content != .mirror else {
            window?.isHidden = true
            window = nil
            controller = nil
            return
        }
        if window == nil {
            let controller = ExternalViewController()
            let window = UIWindow(windowScene: scene)
            window.rootViewController = controller
            window.isHidden = false
            self.window = window
            self.controller = controller
        }
        controller?.show(content)
    }

    func relayout() {
        controller?.view.setNeedsLayout()
    }

    func freeze(_ web: UIView) { controller?.freeze(web) }

    /// Takes the page back, and removes the still picture once the page is there again.
    func thaw() {
        relayout()
        controller?.thaw()
    }

    /// The page's main video, as part of its page, 0...1.
    var videoPlace: CGRect? { didSet { if videoPlace != oldValue { controller?.placeHole() } } }
    /// Set when the correction of whole pages is too slow, or iOS gives no picture of them.
    @Published private(set) var pagesRefused = false

    func pagesNotCorrected(_ refused: Bool) {
        if pagesRefused != refused { pagesRefused = refused }
        relayout()
    }

    /// The picture settings reach the web video through the picture of its page, so the page must not add its own.
    var videoInPicture = false { didSet { if videoInPicture != oldValue { BrowserModel.shared.pushState() } } }

    /// Half the height of the picture in half its width. The Beast is 1920 by 1200, also while iOS reports 1080
    /// lines; the owner wants the squares to stay laid out for that.
    let tall = ChannelCorrection.height

    /// Where the correction works right now, for the settings page.
    var correctionReport: CorrectionReport { controller?.correctionReport ?? .noGlasses }

    func poke() { controller?.poke() }

    func lensMoved() {
        controller?.lensMoved()
        BrowserModel.shared.look(at: LensCentre.shared.offset)
    }

    func aim(_ point: CGPoint) -> CGPoint { controller?.aim(point) ?? point }

    func pointerMoved() { controller?.placePointer() }

    func showSubtitle(_ text: String) {
        controller?.setSubtitle(text)
    }

    func showStatus(_ text: String) {
        controller?.setStatus(text)
    }
}

final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        DisplayCoordinator.shared.attach(windowScene)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        guard let windowScene = scene as? UIWindowScene else { return }
        DisplayCoordinator.shared.detach(windowScene)
    }
}

final class ExternalViewController: UIViewController {
    private let container = UIView()
    private let dimView = UIView()
    private let cursorView = PointerView(frame: .zero)
    private var fade: Task<Void, Never>?
    private let noteLabel = UILabel()
    private let rim = RimFadeView()
    private let guide = SquareGuide()
    private var content = GlassesContent.mirror
    private var renderer: VideoRenderer?
    private var metalView: MTKView?
    private var layerView: PlayerLayerUIView?
    /// Holds everything that is shown live. A corrected picture of it may lie on top.
    private let stage = UIView()
    private let corrector = SurfaceCorrector(overlay: false)
    /// The bars lie over videos that are never photographed, so they have a layer and a correction of their own.
    private let barStage = UIView()
    private let barShade = UIView()
    private let barCorrector = SurfaceCorrector(overlay: true)

    func poke() {
        corrector.poke()
        barCorrector.poke()
    }

    var correctionReport: CorrectionReport {
        let model = AppModel.shared
        if model.fringe.isOff && model.lens.edge == 0 { return .nothingSet }
        switch content {
        case .mirror: return .mirror
        case .pattern: return .direct
        case .enhanced: return .direct
        case .system: return .systemVideo
        case .home, .web:
            if content == .web, BrowserModel.shared.videoFill, !corrector.isRunning {
                return BrowserModel.shared.videoStatus.mode == .gpu ? .direct : .protectedVideo
            }
            if !model.correctPages { return .pagesOff }
            return corrector.report
        }
    }

    func layoutBars() {
        barCorrector.view.frame = view.bounds
        let bar = GlassesBar.shared, model = AppModel.shared
        let shown = bar.visible || bar.dockVisible || bar.message != nil
        guard barHost != nil, shown, !model.fringe.isOff || model.lens.edge != 0 || model.hiddenColour != .nothing else {
            barCorrector.stop()
            barShade.alpha = 1
            return
        }
        barCorrector.eyes = isStereo ? 2 : 1
        barCorrector.shade = barShade
        barCorrector.start(barStage, web: nil)
        barCorrector.poke()
    }

    private func layoutCorrector() {
        corrector.view.frame = view.bounds
        let browser = BrowserModel.shared
        // The page is on the iPhone for a moment; its last corrected picture stays.
        corrector.paused = content == .web && (browser.touch != nil || browser.reaching)
        guard !corrector.paused else { return }
        // A video that cannot correct itself may still be photographed with the page.
        corrector.seeThrough = content == .web && browser.videoStatus.mode == .css
        let wanted = AppModel.shared.pagesNeedWork && !corrector.gaveUp && !isStereo
            && (content == .home || (content == .web && (!browser.videoFill || corrector.seeThrough)))
        guard wanted else {
            if corrector.isRunning { corrector.stop() }
            return
        }
        corrector.start(stage, web: content == .web ? BrowserModel.shared.current : nil)
        corrector.poke()
        placeHole()
    }

    func placeHole() {
        if content == .web, BrowserModel.shared.videoFill {
            corrector.video = CGRect(x: 0, y: 0, width: 1, height: 1)
            return
        }
        guard content == .web, let part = DisplayCoordinator.shared.videoPlace, view.bounds.width > 0,
              let web = container.subviews.first(where: { $0 === BrowserModel.shared.current }) else {
            corrector.video = nil
            return
        }
        let page = web.convert(web.bounds, to: view)
        let video = CGRect(x: page.minX + part.minX * page.width, y: page.minY + part.minY * page.height,
                           width: part.width * page.width, height: part.height * page.height).intersection(page)
        corrector.video = video.isNull ? nil : CGRect(
            x: video.minX / view.bounds.width, y: video.minY / view.bounds.height,
            width: video.width / view.bounds.width, height: video.height / view.bounds.height)
    }

    /// The place in the live picture that is seen at this place, both as parts of the screen area.
    func aim(_ point: CGPoint) -> CGPoint {
        let lens = AppModel.shared.lens, area = container.frame, half = view.bounds.width / 2
        guard corrector.isRunning, !corrector.view.isHidden, lens.edge != 0, half > 0, area.width > 0 else { return point }
        let x = area.minX + point.x * area.width - half, y = area.minY + point.y * area.height - view.bounds.midY
        let scale = CGFloat(lens.scale(at: Float(hypot(x, y) / half)))
        return CGPoint(x: min(max((half + x * scale - area.minX) / area.width, 0), 0.999),
                       y: min(max((view.bounds.midY + y * scale - area.minY) / area.height, 0), 0.999))
    }

    private var barHost: UIHostingController<GlassesBarView>?
    // The same things again for the right eye, while the glasses are in 3D mode.
    private var secondBar: UIHostingController<GlassesBarView>?
    private let secondCursor = PointerView(frame: .zero)
    private let secondSubtitle = FringeLabel()

    private var isStereo: Bool {
        AppModel.shared.glassesStereoOutput
            && (content == .enhanced || (content == .web && BrowserModel.shared.videoFill))
    }

    /// The screen as one eye sees it. Without a double-wide picture the glasses stretch each half.
    private var eyeSize: CGSize {
        let size = view.bounds.size
        return size.width > size.height * 2.4 ? CGSize(width: size.width / 2, height: size.height) : size
    }

    /// Puts something where one eye sees it at the given place.
    private func place(_ item: UIView, at frame: CGRect, eye: Int) {
        let half = view.bounds.width / 2, squeeze = half / max(eyeSize.width, 1)
        item.transform = .identity
        item.frame = frame
        item.center = CGPoint(x: CGFloat(eye) * half + frame.midX * squeeze, y: frame.midY)
        item.transform = CGAffineTransform(scaleX: squeeze, y: 1)
    }

    /// Lays out what lies over a 3D picture, once per eye.
    private func layoutStereo() {
        let on = isStereo
        [secondCursor, secondSubtitle].forEach { $0.isHidden = !on }
        guard on, let first = barHost?.view else {
            secondBar?.willMove(toParent: nil)
            secondBar?.view.removeFromSuperview()
            secondBar?.removeFromParent()
            secondBar = nil
            subtitleLabel.transform = .identity
            barHost?.view.transform = .identity
            cursorView.transform = .identity
            return
        }
        if secondBar == nil {
            let host = UIHostingController(rootView: GlassesBarView(copy: true))
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            addChild(host)
            barStage.addSubview(host.view)
            host.didMove(toParent: self)
            secondBar = host
        }
        let size = eyeSize
        for (eye, bar) in [first, secondBar?.view].enumerated() {
            guard let bar else { continue }
            place(bar, at: CGRect(origin: .zero, size: size), eye: eye)
            barStage.bringSubviewToFront(bar)
        }
        if content == .enhanced {
            secondSubtitle.numberOfLines = 3
            secondSubtitle.textAlignment = .center
            secondSubtitle.textColor = .white
            secondSubtitle.text = subtitleLabel.text
            for (eye, label) in [subtitleLabel, secondSubtitle].enumerated() {
                if label.superview !== view { view.addSubview(label) }
                label.font = .systemFont(ofSize: size.height * 0.05, weight: .semibold)
                place(label, at: CGRect(x: size.width * 0.08, y: size.height * 0.8,
                                        width: size.width * 0.84, height: size.height * 0.18), eye: eye)
            }
        }
        placePointer()
    }
    private var homeHost: UIHostingController<GlassesHomeView>?
    private let subtitleLabel: FringeLabel = {
        let label = FringeLabel()
        label.numberOfLines = 3
        label.textAlignment = .center
        label.textColor = .white
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 1
        label.layer.shadowRadius = 3
        label.layer.shadowOffset = .zero
        return label
    }()

    private let statusLabel: FringeLabel = {
        let label = FringeLabel()
        label.textAlignment = .center
        label.textColor = UIColor(white: 0.85, alpha: 1)
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 1
        label.layer.shadowRadius = 2
        label.layer.shadowOffset = .zero
        return label
    }()

    func setStatus(_ text: String) {
        if statusLabel.superview == nil, !text.isEmpty { view.addSubview(statusLabel) }
        statusLabel.text = text
        view.bringSubviewToFront(statusLabel)
    }

    func setSubtitle(_ text: String) {
        subtitleLabel.text = content == .enhanced || content == .system ? text : ""
        secondSubtitle.text = subtitleLabel.text
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        container.clipsToBounds = true
        dimView.isUserInteractionEnabled = false
        noteLabel.numberOfLines = 0
        noteLabel.textAlignment = .center
        noteLabel.textColor = .white
        noteLabel.backgroundColor = UIColor(white: 0, alpha: 0.78)
        noteLabel.layer.cornerRadius = 16
        noteLabel.clipsToBounds = true
    }

    func show(_ next: GlassesContent) {
        loadViewIfNeeded()
        if next != content {
            content = next
            container.subviews.forEach { $0.removeFromSuperview() }
            stage.subviews.forEach { $0.removeFromSuperview() }
            corrector.stop()
            barStage.subviews.forEach { $0.removeFromSuperview() }
            barCorrector.stop()
            view.subviews.forEach { $0.removeFromSuperview() }
            metalView = nil
            renderer = nil
            layerView = nil
            homeHost?.willMove(toParent: nil)
            homeHost?.removeFromParent()
            homeHost = nil
            barHost?.willMove(toParent: nil)
            barHost?.removeFromParent()
            barHost = nil
            secondBar?.willMove(toParent: nil)
            secondBar?.removeFromParent()
            secondBar = nil
            GlassesBar.shared.hide()
            switch next {
            case .home:
                let host = UIHostingController(rootView: GlassesHomeView())
                host.safeAreaRegions = []
                host.view.backgroundColor = .black
                addChild(host)
                container.addSubview(host.view)
                host.didMove(toParent: self)
                homeHost = host
                stage.addSubview(container)
            case .enhanced, .pattern:
                let renderer = VideoRenderer(role: .glasses)
                let metal = VideoRenderer.makeView(delegate: renderer)
                self.renderer = renderer
                metalView = metal
                view.addSubview(metal)
            case .system:
                let layerView = PlayerLayerUIView()
                layerView.playerLayer.player = PlayerEngine.shared.player
                self.layerView = layerView
                container.addSubview(layerView)
                stage.addSubview(container)
            case .web:
                stage.addSubview(container)
                stage.addSubview(dimView)
                stage.addSubview(noteLabel)
            case .mirror:
                break
            }
            if next != .mirror, next != .pattern {
                view.addSubview(stage)
                view.addSubview(corrector.view)
                barShade.addSubview(barStage)
                view.addSubview(barShade)
                view.addSubview(barCorrector.view)
                view.addSubview(cursorView)
            }
            if next == .enhanced || next == .system {
                view.addSubview(subtitleLabel)
            }
            if next == .web || next == .enhanced || next == .system {
                let host = UIHostingController(rootView: GlassesBarView())
                host.safeAreaRegions = []
                host.view.backgroundColor = .clear
                host.view.isUserInteractionEnabled = false
                addChild(host)
                barStage.addSubview(host.view)
                host.didMove(toParent: self)
                barHost = host
                view.addSubview(cursorView)
                cursorView.alpha = 0
            }
        }
        view.addSubview(rim)
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        DisplayCoordinator.shared.updateInfo()
        let surface = view.bounds.size
        guard surface.width > 0, surface.height > 0 else { return }
        [subtitleLabel, cursorView].forEach { $0.transform = .identity }
        stage.frame = view.bounds
        barShade.frame = view.bounds
        barStage.frame = view.bounds
        barHost?.view.transform = .identity

        if let metalView, let screen = view.window?.windowScene?.screen {
            metalView.frame = view.bounds
            let scale = screen.nativeScale
            metalView.contentScaleFactor = scale
            metalView.drawableSize = CGSize(width: (surface.width * scale).rounded(),
                                            height: (surface.height * scale).rounded())
            metalView.preferredFramesPerSecond = screen.maximumFramesPerSecond
        }
        // Subtitles sit low inside the virtual screen.
        let screenArea = ScreenGeometry.layout(content: surface, surface: surface,
                                               settings: AppModel.shared.screen).screen
        subtitleLabel.font = .systemFont(ofSize: screenArea.height * 0.05, weight: .semibold)
        subtitleLabel.frame = CGRect(x: screenArea.minX + screenArea.width * 0.08,
                                     y: screenArea.maxY - screenArea.height * 0.2,
                                     width: screenArea.width * 0.84, height: screenArea.height * 0.18)
        view.bringSubviewToFront(subtitleLabel)
        statusLabel.font = .monospacedDigitSystemFont(ofSize: surface.height * 0.026, weight: .medium)
        statusLabel.frame = CGRect(x: 0, y: surface.height * 0.02, width: surface.width, height: surface.height * 0.04)
        if content == .system { layoutSystemVideo(surface) }
        if content == .web { layoutWeb(surface) }
        if content == .home {
            container.frame = screenArea
            homeHost?.view.frame = container.bounds
            placePointer()
        }
        if content == .enhanced { container.frame = screenArea }
        if let bar = barHost?.view {
            bar.frame = container.frame
            view.bringSubviewToFront(cursorView)
        }
        // The fade follows the picture's own border, also when the screen is made smaller.
        rim.frame = content == .web || content == .home || content == .system ? container.frame : screenArea
        rim.width = CGFloat(AppModel.shared.lens.fade)
        view.bringSubviewToFront(rim)
        if guide.superview !== view { view.addSubview(guide) }
        guide.transform = .identity
        guide.frame = view.bounds
        moveGuide()
        guide.isHidden = isStereo || (AppModel.shared.guideCell == nil && AppModel.shared.guideRadial == nil)
        // The writing has the numbers in it.
        let numbers = !WritingCard.patterns.contains(AppModel.shared.testPattern)
        if let square = AppModel.shared.guideRadial {
            guide.show(square, columns: ChannelCorrection.columns, rows: ChannelCorrection.rows,
                       circles: AppModel.shared.correction.ringBorders.map { CGFloat($0) }, numbers: numbers)
        } else {
            guide.show(AppModel.shared.guideCell, columns: ChannelCorrection.columns, rows: ChannelCorrection.rows,
                       numbers: numbers)
        }
        view.bringSubviewToFront(guide)
        rim.alpha = isStereo ? 0 : 1
        layoutStereo()
        layoutCorrector()
        layoutBars()
        if FringeDrawing.hide != AppModel.shared.hiddenColour.rawValue {
            FringeDrawing.hide = AppModel.shared.hiddenColour.rawValue
            [cursorView, secondCursor, subtitleLabel, secondSubtitle, statusLabel].forEach { $0.setNeedsDisplay() }
        }
        colourLabels()
    }

    private func layoutSystemVideo(_ surface: CGSize) {
        var size = PlayerEngine.shared.player.currentItem?.presentationSize ?? .zero
        if size.width <= 0 { size = surface }
        let layout = ScreenGeometry.layout(content: size, surface: surface, settings: AppModel.shared.screen)
        container.frame = layout.screen
        layerView?.frame = layout.picture.offsetBy(dx: -layout.screen.minX, dy: -layout.screen.minY)
    }

    /// Leaves a still picture of the page where it was.
    func freeze(_ web: UIView) {
        guard web.superview === container, let still = web.snapshotView(afterScreenUpdates: false) else { return }
        stills.forEach { $0.removeFromSuperview() }
        still.frame = web.frame
        container.addSubview(still)
        stills = [still]
    }

    /// Pictures of a page that is on the iPhone for a moment.
    private var stills: [UIView] = []

    func thaw() {
        let old = stills
        stills = []
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            old.forEach { $0.removeFromSuperview() }
        }
    }

    private func layoutWeb(_ surface: CGSize) {
        let browser = BrowserModel.shared
        guard browser.touch == nil, !browser.reaching else { return }   // the page is on the iPhone for a moment
        let screen = ScreenGeometry.layout(content: surface, surface: surface, settings: isStereo ? ScreenSettings() : AppModel.shared.screen).screen
        container.frame = screen
        // In full-screen video only the active tab is shown, across the whole screen.
        let panes = browser.videoFill ? [browser.state.selected] : browser.state.paneTabs()
        let frames = browser.videoFill ? [container.bounds] : browser.state.layout.frames(in: container.bounds)
        let wanted: [WKWebView] = panes.map { browser.view(for: $0.id) }

        for old in container.subviews where !wanted.contains(where: { $0 === old }) && !stills.contains(old) {
            old.removeFromSuperview()
        }
        let gap: CGFloat = wanted.count > 1 ? 4 : 0
        // At zoom 1 the whole screen is 1920 page points wide, like a normal computer screen.
        let base = Double(surface.width) / 1920
        for (index, web) in wanted.enumerated() where index < frames.count {
            if web.superview !== container { container.addSubview(web) }
            web.autoresizingMask = []
            web.frame = frames[index].insetBy(dx: gap, dy: gap)
            web.pageZoom = max(browser.zoom * base, 0.2)
            web.layer.cornerRadius = wanted.count > 1 ? 10 : 0
            web.clipsToBounds = true
            let active = wanted.count > 1 && panes[index].id == browser.state.selectedID
            web.layer.borderWidth = active ? 2 : 0
            web.layer.borderColor = UIColor(Theme.accent).cgColor
        }
        stills.forEach { container.bringSubviewToFront($0) }

        browser.placed(in: CGRect(x: screen.minX / surface.width, y: (screen.midY - surface.height / 2) / (surface.width / 2),
                                  width: screen.width / surface.width, height: 0))

        dimView.frame = view.bounds
        dimView.backgroundColor = UIColor.black.withAlphaComponent(browser.dim)
        noteLabel.text = DisplayCoordinator.shared.note
        noteLabel.isHidden = DisplayCoordinator.shared.note.isEmpty
        noteLabel.font = .systemFont(ofSize: surface.height * 0.035, weight: .medium)
        let fit = noteLabel.sizeThatFits(CGSize(width: surface.width * 0.6, height: .greatestFiniteMagnitude))
        let noteHeight = min(fit.height + surface.height * 0.03, surface.height * 0.4)
        noteLabel.frame = CGRect(x: surface.width * 0.18, y: surface.height * 0.96 - noteHeight,
                                 width: surface.width * 0.64, height: noteHeight)
        stage.bringSubviewToFront(noteLabel)
        placePointer()
    }

    /// Moves only the pointer, without laying out the pages again. It fades when left alone.
    func placePointer() {
        guard content != .mirror, content != .pattern else { return }
        let browser = BrowserModel.shared
        let height = max(view.bounds.height / 1080, 0.5) * 24 * browser.pointerSize
        cursorView.show(style: browser.pointerStyle, kind: browser.pointerKind)
        if isStereo {
            let size = eyeSize
            let point = CGPoint(x: browser.cursor.x * size.width, y: browser.cursor.y * size.height)
            let way = moves(x: Float(browser.cursor.x * 2 - 1), y: Float((browser.cursor.y * 2 - 1) * size.height / size.width))
            [cursorView, secondCursor].forEach { $0.spread(red: way.red, green: way.green, blue: way.blue) }
            secondCursor.show(style: browser.pointerStyle, kind: browser.pointerKind)
            for (eye, cursor) in [cursorView, secondCursor].enumerated() {
                if cursor.superview !== view { view.addSubview(cursor) }
                place(cursor, at: cursor.frame(at: point, height: height), eye: eye)
                view.bringSubviewToFront(cursor)
            }
            secondCursor.alpha = 1
            fadePointer()
            return
        }
        cursorView.transform = .identity
        let point = CGPoint(x: container.frame.minX + browser.cursor.x * container.frame.width,
                            y: container.frame.minY + browser.cursor.y * container.frame.height)
        colourPointer(at: point)
        cursorView.frame = cursorView.frame(at: point, height: height)
        view.bringSubviewToFront(cursorView)
        fadePointer()
    }

    /// Where red and blue go at a place on the glasses, in points.
    private func moves(x: Float, y: Float) -> (red: CGPoint, green: CGPoint, blue: CGPoint) {
        let fix = AppModel.shared.fringe, red = fix.red(x: x, y: y), blue = fix.blue(x: x, y: y), green = fix.green(x: x, y: y)
        let pixel = 1 / max(view.window?.screen.nativeScale ?? 1, 1)   // settings are in display pixels
        return (CGPoint(x: CGFloat(red.x) * pixel, y: CGFloat(red.y) * pixel),
                CGPoint(x: CGFloat(green.x) * pixel, y: CGFloat(green.y) * pixel),
                CGPoint(x: CGFloat(blue.x) * pixel, y: CGFloat(blue.y) * pixel))
    }

    private func moves(at point: CGPoint) -> (red: CGPoint, green: CGPoint, blue: CGPoint) {
        let half = max(view.bounds.width / 2, 1)
        return moves(x: Float((point.x - half) / half), y: Float((point.y - view.bounds.midY) / half))
    }

    private func colourPointer(at point: CGPoint) {
        let way = moves(at: point)
        cursorView.spread(red: way.red, green: way.green, blue: way.blue)
    }

    /// Subtitles and short notes are drawn by the app itself, so they are corrected while they are drawn.
    private func colourLabels() {
        let low = isStereo ? moves(x: 0, y: 0.45) : moves(at: CGPoint(x: subtitleLabel.frame.midX, y: subtitleLabel.frame.midY))
        [subtitleLabel, secondSubtitle].forEach { $0.spread(red: low.red, green: low.green, blue: low.blue) }
        let top = moves(at: CGPoint(x: statusLabel.frame.midX, y: statusLabel.frame.midY))
        statusLabel.spread(red: top.red, green: top.green, blue: top.blue)
    }

    /// The middle of the lens has moved over the picture.
    func lensMoved() {
        corrector.redraw()
        barCorrector.redraw()
        colourLabels()
        if !isStereo, container.frame.width > 0 {
            let cursor = BrowserModel.shared.cursor
            colourPointer(at: CGPoint(x: container.frame.minX + cursor.x * container.frame.width,
                                      y: container.frame.minY + cursor.y * container.frame.height))
        }
        moveGuide()
    }

    private func moveGuide() {
        let offset = LensCentre.shared.offset, half = view.bounds.width / 2
        guide.transform = CGAffineTransform(translationX: CGFloat(offset.x) * half, y: CGFloat(offset.y) * half)
    }

    private func fadePointer() {
        cursorView.alpha = 1
        fade?.cancel()
        fade = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            UIView.animate(withDuration: 0.3) {
                self?.cursorView.alpha = 0
                self?.secondCursor.alpha = 0
            }
        }
    }
}

/// Fades the outer edges to black, where the lenses blur and smear the most.
final class RimFadeView: UIView {
    /// Fraction of the screen's width that fades at each side.
    var width: CGFloat = 0 { didSet { setNeedsLayout() } }
    private let sides = (0..<4).map { _ in CAGradientLayer() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let ends = [(CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)), (CGPoint(x: 1, y: 0.5), CGPoint(x: 0, y: 0.5)),
                    (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)), (CGPoint(x: 0.5, y: 1), CGPoint(x: 0.5, y: 0))]
        for (side, end) in zip(sides, ends) {
            side.colors = [UIColor.black.cgColor, UIColor.clear.cgColor]
            side.startPoint = end.0
            side.endPoint = end.1
            layer.addSublayer(side)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        isHidden = width <= 0
        let w = bounds.width * width, h = w / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sides[0].frame = CGRect(x: 0, y: 0, width: w, height: bounds.height)
        sides[1].frame = CGRect(x: bounds.width - w, y: 0, width: w, height: bounds.height)
        sides[2].frame = CGRect(x: 0, y: 0, width: bounds.width, height: h)
        sides[3].frame = CGRect(x: 0, y: bounds.height - h, width: bounds.width, height: h)
        CATransaction.commit()
    }
}

/// The pointer on the glasses. It turns to the accent colour over links and to a text bar over text boxes.
final class PointerView: UIView {
    private var style = BrowserModel.PointerStyle.arrow
    private var kind = BrowserModel.PointerKind.arrow

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.45
        layer.shadowRadius = 2.5
        layer.shadowOffset = CGSize(width: 0, height: 1)
    }

    required init?(coder: NSCoder) { nil }

    func show(style: BrowserModel.PointerStyle, kind: BrowserModel.PointerKind) {
        guard style != self.style || kind != self.kind else { return }
        self.style = style
        self.kind = kind
        setNeedsDisplay()
    }

    /// The arrow's tip, or the middle of the other shapes, is the point that gets clicked.
    func frame(at point: CGPoint, height: CGFloat) -> CGRect {
        shape(at: point, height: height).insetBy(dx: -Self.room, dy: -Self.room)
    }

    /// Space around the shape for red and blue that are moved out of it.
    private static let room: CGFloat = 14

    private func shape(at point: CGPoint, height: CGFloat) -> CGRect {
        if kind == .text {
            return CGRect(x: point.x - height * 0.25, y: point.y - height / 2, width: height * 0.5, height: height)
        }
        if style == .dot {
            let side = height * (kind == .link ? 1.1 : 0.75)
            return CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        }
        return CGRect(x: point.x - height * 0.06, y: point.y - height * 0.06, width: height * 0.8, height: height)
    }

    private var red = CGPoint.zero
    private var green = CGPoint.zero
    private var blue = CGPoint.zero

    /// Draws red and blue a little beside the rest, so the lens brings them together again.
    func spread(red: CGPoint, green: CGPoint, blue: CGPoint) {
        guard FringeDrawing.differ(red, self.red) || FringeDrawing.differ(green, self.green) || FringeDrawing.differ(blue, self.blue) else { return }
        self.red = red
        self.green = green
        self.blue = blue
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        FringeDrawing.draw(in: bounds, scale: contentScaleFactor, red: red, green: green, blue: blue) { drawShape() }
    }

    private func drawShape() {
        let accent = UIColor(Theme.accent)
        let inner = CGRect(x: 0, y: 0, width: bounds.width - 2 * Self.room, height: bounds.height - 2 * Self.room)
        let w = inner.width, h = inner.height
        guard w > 0, h > 0, let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        context.translateBy(x: Self.room, y: Self.room)
        defer { context.restoreGState() }
        if kind == .text {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: w * 0.15, y: h * 0.06))
            path.addLine(to: CGPoint(x: w * 0.85, y: h * 0.06))
            path.move(to: CGPoint(x: w * 0.5, y: h * 0.06))
            path.addLine(to: CGPoint(x: w * 0.5, y: h * 0.94))
            path.move(to: CGPoint(x: w * 0.15, y: h * 0.94))
            path.addLine(to: CGPoint(x: w * 0.85, y: h * 0.94))
            path.lineCapStyle = .round
            path.lineWidth = max(h * 0.13, 2.5)
            UIColor.black.setStroke()
            path.stroke()
            path.lineWidth = max(h * 0.06, 1.2)
            UIColor.white.setStroke()
            path.stroke()
            return
        }
        if style == .dot {
            let line = max(h * 0.1, 1.5)
            let circle = UIBezierPath(ovalIn: inner.insetBy(dx: line, dy: line))
            (kind == .link ? accent.withAlphaComponent(0.35) : UIColor(white: 1, alpha: 0.85)).setFill()
            circle.fill()
            (kind == .link ? accent : UIColor(white: 0, alpha: 0.6)).setStroke()
            circle.lineWidth = line
            circle.stroke()
            return
        }
        // A slim arrowhead with soft corners.
        let points = [(0.08, 0.06), (0.90, 0.56), (0.50, 0.63), (0.27, 0.94)].map { CGPoint(x: $0.0 * w, y: $0.1 * h) }
        let path = UIBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach { path.addLine(to: $0) }
        path.close()
        path.lineJoinStyle = .round
        path.lineWidth = max(h * 0.11, 2)
        UIColor.black.setStroke()
        path.stroke()
        (kind == .link ? accent : .white).setFill()
        path.fill()
    }
}
