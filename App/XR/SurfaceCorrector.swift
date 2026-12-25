import Metal
import NebulaCore
import UIKit
import WebKit

/// Puts the lens correction and the picture settings over whole web pages and the home screen.
/// iOS cannot bend a web page itself, so a picture of it is taken, corrected on the GPU and laid over the
/// live page. It takes pictures quickly while something moves and slowly while nothing does.
/// A video inside the page is left open, because it corrects itself at its full frame rate.
@MainActor
final class SurfaceCorrector: NSObject {
    final class Surface: UIView {
        override class var layerClass: AnyClass { CAMetalLayer.self }
        var metal: CAMetalLayer { layer as! CAMetalLayer }
    }

    let view = Surface()
    /// Where a video is, 0...1. It stays live, because it corrects itself.
    var video: CGRect? {
        didSet {
            guard video != oldValue else { return }
            dirty = true
            if video == nil { videoShows = false }
        }
    }
    /// The video cannot correct itself. If iOS lets it be photographed, it is corrected with the page.
    var seeThrough = false { didSet { if seeThrough != oldValue { dirty = true } } }
    private var videoShows = false {
        didSet {
            guard videoShows != oldValue else { return }
            dirty = true
            DisplayCoordinator.shared.videoInPicture = videoShows
        }
    }
    private var darkSince: Double?
    private var hole: CGRect? { seeThrough && videoShows ? nil : video }

    /// Takes no new pictures and leaves the last one.
    var paused = false
    /// Two pictures side by side, one for each eye.
    var eyes = 1 { didSet { if eyes != oldValue { dirty = true } } }
    /// Bars over something else: clear around, and only the lens is corrected.
    private let overlay: Bool
    /// Holds the live bars. It becomes clear once the corrected ones are there, if iOS still photographs them then.
    weak var shade: UIView?
    private var shadeWorks = true
    private var drawnWell = 0
    private(set) var gaveUp = false

    private weak var stage: UIView?
    private weak var web: WKWebView?
    private var link: CADisplayLink?
    private var frames: [(buffer: MTLBuffer, context: CGContext, texture: MTLTexture)] = []
    private var next = 0
    private var size = CGSize.zero
    private var last = 0.0
    private var busyUntil = 0.0
    private var cost = 0.012
    private var taken = 0
    private var failures = 0
    private var fingerprint: UInt64 = 0
    private var flat = false
    private var trusted = false
    private var checking = false
    private var dirty = true
    private var lastParams = Data()
    private var lastSquares: [Float] = []

    init(overlay: Bool) {
        self.overlay = overlay
        super.init()
        trusted = overlay
        view.metal.device = MetalContext.shared?.device
        view.metal.pixelFormat = .bgra8Unorm
        view.metal.framebufferOnly = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.metal.isOpaque = false
        view.isUserInteractionEnabled = false
        view.isHidden = true
    }

    var isRunning: Bool { link != nil }
    /// Too slow to follow movement: then a page is corrected as soon as it rests.
    private var calm = false
    private var poked = 0.0

    var report: CorrectionReport {
        if gaveUp { return .refused }
        guard isRunning, !view.isHidden else { return .starting }
        return calm ? .resting(milliseconds: Int(cost * 1000)) : .running(milliseconds: Int(cost * 1000))
    }

    func start(_ stage: UIView, web: WKWebView?) {
        if self.web !== web {
            self.web = web
            trusted = web == nil
            view.isHidden = true
        }
        self.stage = stage
        guard link == nil, !gaveUp else { return }
        dirty = true
        poke()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        frames = []
        size = .zero
        view.isHidden = true
        drawnWell = 0
        paused = false
    }

    /// Draws the picture it has again, for a lens that has moved.
    func redraw() {
        if isRunning, trusted, !view.isHidden { draw() }
    }

    /// Something is about to move.
    func poke() {
        poked = CACurrentMediaTime()
        busyUntil = poked + 1
    }

    @objc private func tick() {
        guard !paused, UIApplication.shared.applicationState != .background, let stage else { return }
        let now = CACurrentMediaTime()
        if calm, now - poked < 0.25 {
            view.isHidden = true   // the live page moves smoothly; the correction is back when it rests
            return
        }
        let heat = ProcessInfo.processInfo.thermalState
        let slow = heat == .serious || heat == .critical ? 2.0 : 1.0
        // Leaves more than half of the time for the page itself.
        let interval = (now < busyUntil ? max(1.0 / 60, cost * 2.2) : 0.15) * slow
        guard now - last >= interval - 0.002 else { return }
        last = now
        guard capture(stage) else {
            failures += 1
            if failures > 20 { giveUp() }
            return
        }
        failures = 0
        cost = cost * 0.9 + (CACurrentMediaTime() - now) * 0.1
        taken += 1
        if taken > 30, cost > 0.035, !overlay { calm = true }
        if cost < 0.022 { calm = false }
        if !trusted {
            check()
            return
        }
        draw()
    }

    private func giveUp() {
        stop()
        guard !overlay else { return }
        gaveUp = true
        DisplayCoordinator.shared.pagesNotCorrected(true)
        // Another page, or a quieter moment, may work.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            self?.gaveUp = false
            self?.failures = 0
            DisplayCoordinator.shared.pagesNotCorrected(false)
        }
    }

    // MARK: Picture of the page

    private func prepare(_ wanted: CGSize) -> Bool {
        if wanted == size, !frames.isEmpty { return true }
        guard let device = MetalContext.shared?.device else { return false }
        let width = Int(wanted.width), height = Int(wanted.height), row = (width * 4 + 255) / 256 * 256
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return false }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                  height: height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .shaderRead
        frames = (0..<3).compactMap { _ in
            guard let buffer = device.makeBuffer(length: row * height, options: .storageModeShared),
                  let texture = buffer.makeTexture(descriptor: descriptor, offset: 0, bytesPerRow: row),
                  let context = CGContext(data: buffer.contents(), width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: row, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                              | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            return (buffer, context, texture)
        }
        guard frames.count == 3 else {
            frames = []
            return false
        }
        size = wanted
        view.metal.drawableSize = wanted
        dirty = true
        return true
    }

    private func capture(_ stage: UIView) -> Bool {
        let scale = stage.window?.screen.nativeScale ?? 1
        guard prepare(CGSize(width: (stage.bounds.width * scale).rounded(), height: (stage.bounds.height * scale).rounded()))
        else { return false }
        next = (next + 1) % frames.count
        let context = frames[next].context
        context.saveGState()
        if overlay {
            context.clear(CGRect(origin: .zero, size: size))
        } else {
            context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(origin: .zero, size: size))
        }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: scale, y: -scale)
        UIGraphicsPushContext(context)
        let done = stage.drawHierarchy(in: stage.bounds, afterScreenUpdates: false)
        UIGraphicsPopContext()
        context.restoreGState()
        guard done else { return false }

        let words = frames[next].buffer.length / 4
        let pixels = frames[next].buffer.contents().bindMemory(to: UInt32.self, capacity: words)
        var mark: UInt64 = 14_695_981_039_346_656_037
        var same = true
        let first = pixels[words / 2] & 0x00F8_F8F8
        for i in stride(from: 0, to: words, by: 101) {
            mark = (mark ^ UInt64(pixels[i])) &* 1_099_511_628_211
            if pixels[i] & 0x00F8_F8F8 != first { same = false }
        }
        flat = same
        if overlay { watchShade(empty: same && pixels[words / 2] == 0) } else { watchVideo(pixels) }
        if mark != fingerprint {
            fingerprint = mark
            dirty = true
            busyUntil = max(busyUntil, CACurrentMediaTime() + 0.4)
        }
        return true
    }

    /// A protected or otherwise hidden video is black in the picture; then the live one has to stay.
    private func watchVideo(_ pixels: UnsafeMutablePointer<UInt32>) {
        guard seeThrough, let video else { return }
        let row = frames[next].context.bytesPerRow / 4
        var light = 0, all = 0
        for j in 1..<16 {
            for i in 1..<24 {
                let x = Int((video.minX + video.width * CGFloat(i) / 24) * size.width)
                let y = Int((video.minY + video.height * CGFloat(j) / 16) * size.height)
                guard x >= 0, y >= 0, x < Int(size.width), y < Int(size.height) else { continue }
                all += 1
                let c = pixels[y * row + x]
                if max(c & 0xFF, (c >> 8) & 0xFF, (c >> 16) & 0xFF) > 14 { light += 1 }
            }
        }
        guard all > 0 else { return }
        let now = CACurrentMediaTime()
        if light * 100 > all * 35 {
            videoShows = true
            darkSince = nil
        } else if light * 100 < all * 2, videoShows {
            darkSince = darkSince ?? now
            if now - (darkSince ?? now) > 1.5 { videoShows = false }
        }
    }

    /// Makes the live bars clear once the corrected ones are drawn, so that nothing is seen twice.
    private func watchShade(empty: Bool) {
        guard let shade, shadeWorks else { return }
        if !empty {
            drawnWell += 1
            if drawnWell == 4 { shade.alpha = 0 }
        } else if shade.alpha == 0, drawnWell < 12 {
            shade.alpha = 1   // iOS gives no picture of what is clear, so both stay
            shadeWorks = false
        }
    }

    /// If iOS gives an empty picture of a page that is not empty, the live page must stay in view.
    private func check() {
        if !flat {
            trusted = true
            draw()
            return
        }
        guard !checking, let web, !web.isLoading, web.url != nil else { return }
        checking = true
        let settings = WKSnapshotConfiguration()
        settings.snapshotWidth = 64
        web.takeSnapshot(with: settings) { [weak self] image, _ in
            Task { @MainActor in
                guard let self else { return }
                self.checking = false
                guard self.flat, !self.trusted, let image, !Self.isFlat(image) else { return }
                self.giveUp()
            }
        }
    }

    private static func isFlat(_ image: UIImage) -> Bool {
        guard let picture = image.cgImage else { return true }
        let side = 32
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return true }
        var low = 255, high = 0
        for i in 0..<side * side * 4 where i % 4 != 3 {
            low = min(low, Int(data[i]))
            high = max(high, Int(data[i]))
        }
        return high - low < 24
    }

    // MARK: Drawing

    private func draw() {
        guard let metal = MetalContext.shared, !frames.isEmpty else { return }
        var params = AppModel.shared.pageParams()
        params.texelWidth = Float(1 / size.width)
        params.texelHeight = Float(1 / size.height)
        params.viewportWidth = Float(size.width)
        params.viewportHeight = Float(size.height)
        params.lensCenterX = Float(size.width / CGFloat(2 * eyes))
        params.lensCenterY = Float(size.height / 2)
        params.lensHalfWidth = Float(size.width / CGFloat(2 * eyes))
        let bytes = withUnsafeBytes(of: &params) { Data($0) }
        let wanted = AppModel.shared.fringe.cellNumbers
        guard dirty || bytes != lastParams || wanted != lastSquares else { return }
        guard let drawable = view.metal.nextDrawable() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let command = metal.queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        dirty = false
        lastParams = bytes
        lastSquares = wanted
        encoder.setRenderPipelineState(overlay ? metal.overlay : metal.pipeline)
        let squares = AppModel.shared.fringe.cellNumbers
        encoder.setFragmentBytes(squares, length: squares.count * MemoryLayout<Float>.stride, index: 2)
        encoder.setFragmentTexture(frames[next].texture, index: 0)
        encoder.setFragmentTexture(AppModel.shared.table.texture ?? metal.blankTable, index: 1)
        encoder.setFragmentTexture(metal.blank, index: 2)
        for eye in 0..<eyes {
            params.lensCenterX = Float(size.width / CGFloat(2 * eyes) * CGFloat(2 * eye + 1))
            encoder.setFragmentBytes(&params, length: MemoryLayout<NXParams>.stride, index: 0)
            for area in eyes == 1 ? around(hole) : half(eye) {
                encoder.setScissorRect(area)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
        view.isHidden = false
    }

    private func half(_ eye: Int) -> [MTLScissorRect] {
        let width = Int(size.width) / 2, height = Int(size.height)
        return width > 0 && height > 0 ? [MTLScissorRect(x: eye * width, y: 0, width: width, height: height)] : []
    }

    /// The whole screen, or the four strips around the part that stays live.
    private func around(_ hole: CGRect?) -> [MTLScissorRect] {
        let width = Int(size.width), height = Int(size.height)
        func strip(_ x: Int, _ y: Int, _ right: Int, _ bottom: Int) -> MTLScissorRect? {
            right > x && bottom > y ? MTLScissorRect(x: x, y: y, width: right - x, height: bottom - y) : nil
        }
        guard let hole else { return [strip(0, 0, width, height)].compactMap { $0 } }
        func inside(_ value: CGFloat, _ limit: Int) -> Int { min(max(Int((value * CGFloat(limit)).rounded()), 0), limit) }
        let left = inside(hole.minX, width), right = inside(hole.maxX, width)
        let top = inside(hole.minY, height), bottom = inside(hole.maxY, height)
        return [strip(0, 0, width, top), strip(0, bottom, width, height),
                strip(0, top, left, bottom), strip(right, top, width, bottom)].compactMap { $0 }
    }
}

/// What the colour correction does right now.
enum CorrectionReport: Equatable {
    case noGlasses, nothingSet, pagesOff, starting, refused, mirror, systemVideo, protectedVideo, direct
    case running(milliseconds: Int)
    case resting(milliseconds: Int)
}
