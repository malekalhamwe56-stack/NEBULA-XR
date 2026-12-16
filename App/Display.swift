import AVFoundation
import MetalKit
import NebulaCore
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
    case mirror, enhanced, system, web, pattern

    var title: String {
        switch self {
        case .mirror: return "iPhone mirror"
        case .enhanced: return "Enhanced video"
        case .system: return "System video"
        case .web: return "Web pages"
        case .pattern: return "Test pattern"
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
    @Published var showWeb = false { didSet { refresh() } }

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
        refresh()
    }

    func detach(_ scene: UIWindowScene) {
        guard scene === self.scene else { return }
        self.scene = nil
        info = nil
        showWeb = false
        refresh()
    }

    func updateInfo() {
        guard let screen = scene?.screen else { return }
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
            if model.testPattern != 0 {
                wanted = .pattern
            } else if showWeb {
                wanted = .web
            } else if showVideo, player.video != nil {
                wanted = model.needsRenderer && !player.isProtected ? .enhanced : .system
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
    private let cursorView = ArrowCursorView(frame: CGRect(x: 0, y: 0, width: 26, height: 38))
    private var content = GlassesContent.mirror
    private var renderer: VideoRenderer?
    private var metalView: MTKView?
    private var layerView: PlayerLayerUIView?
    private let subtitleLabel: UILabel = {
        let label = UILabel()
        label.numberOfLines = 3
        label.textAlignment = .center
        label.textColor = .white
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 1
        label.layer.shadowRadius = 3
        label.layer.shadowOffset = .zero
        return label
    }()

    private let statusLabel: UILabel = {
        let label = UILabel()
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
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        container.clipsToBounds = true
        dimView.isUserInteractionEnabled = false
    }

    func show(_ next: GlassesContent) {
        loadViewIfNeeded()
        if next != content {
            content = next
            container.subviews.forEach { $0.removeFromSuperview() }
            view.subviews.forEach { $0.removeFromSuperview() }
            metalView = nil
            renderer = nil
            layerView = nil
            switch next {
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
                view.addSubview(container)
            case .web:
                view.addSubview(container)
                view.addSubview(dimView)
                view.addSubview(cursorView)
            case .mirror:
                break
            }
            if next == .enhanced || next == .system {
                view.addSubview(subtitleLabel)
            }
        }
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        DisplayCoordinator.shared.updateInfo()
        let surface = view.bounds.size
        guard surface.width > 0, surface.height > 0 else { return }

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
    }

    private func layoutSystemVideo(_ surface: CGSize) {
        var size = PlayerEngine.shared.player.currentItem?.presentationSize ?? .zero
        if size.width <= 0 { size = surface }
        let layout = ScreenGeometry.layout(content: size, surface: surface, settings: AppModel.shared.screen)
        container.frame = layout.screen
        layerView?.frame = layout.picture.offsetBy(dx: -layout.screen.minX, dy: -layout.screen.minY)
    }

    private func layoutWeb(_ surface: CGSize) {
        let browser = BrowserModel.shared
        let screen = ScreenGeometry.layout(content: surface, surface: surface, settings: AppModel.shared.screen).screen
        container.frame = screen
        // In full-screen video only the active tab is shown, across the whole screen.
        let panes = browser.videoFill ? [browser.state.selected] : browser.state.paneTabs()
        let frames = browser.videoFill ? [container.bounds] : browser.state.layout.frames(in: container.bounds)
        cursorView.isHidden = browser.videoFill
        let wanted: [WKWebView] = panes.map { browser.view(for: $0.id) }

        for old in container.subviews where !wanted.contains(where: { $0 === old }) {
            old.removeFromSuperview()
        }
        let gap: CGFloat = wanted.count > 1 ? 2 : 0
        for (index, web) in wanted.enumerated() where index < frames.count {
            if web.superview !== container { container.addSubview(web) }
            web.autoresizingMask = []
            web.frame = frames[index].insetBy(dx: gap, dy: gap)
            web.pageZoom = browser.zoom
        }

        dimView.frame = view.bounds
        dimView.backgroundColor = UIColor.black.withAlphaComponent(browser.dim)
        if let index = panes.firstIndex(where: { $0.id == browser.state.selectedID }), index < frames.count {
            let pane = frames[index].offsetBy(dx: screen.minX, dy: screen.minY)
            // The arrow's tip is the point that gets clicked.
            let scale = max(surface.height / 1080, 0.8)
            cursorView.frame = CGRect(x: pane.minX + browser.cursor.x * pane.width - 2 * scale,
                                      y: pane.minY + browser.cursor.y * pane.height - 2 * scale,
                                      width: 26 * scale, height: 38 * scale)
            view.bringSubviewToFront(cursorView)
        }
    }
}

/// A desktop-style arrow pointer: white with a black outline, tip at the top left.
final class ArrowCursorView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 2
        layer.shadowOffset = CGSize(width: 1, height: 2)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        // Drawn on a 13 × 19 grid, like the classic arrow.
        let sx = bounds.width / 13, sy = bounds.height / 19
        let points: [(CGFloat, CGFloat)] = [(1, 1), (1, 16), (4.6, 12.6), (7, 18), (9.4, 17), (7.1, 11.7), (12, 11.7)]
        let path = UIBezierPath()
        for (index, point) in points.enumerated() {
            let p = CGPoint(x: point.0 * sx, y: point.1 * sy)
            index == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.close()
        path.lineJoinStyle = .round
        path.lineWidth = max(sx * 1.1, 1.5)
        UIColor.white.setFill()
        path.fill()
        UIColor.black.setStroke()
        path.stroke()
    }
}
