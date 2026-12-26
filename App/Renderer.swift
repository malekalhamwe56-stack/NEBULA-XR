import AVFoundation
import MetalKit
import NebulaCore
import SwiftUI
#if canImport(MetalFX) && !targetEnvironment(simulator)
import MetalFX
#endif

@MainActor
final class MetalContext {
    static let shared = MetalContext()

    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let blank: MTLTexture
    let blankTable: MTLTexture
    let ambient: MTLRenderPipelineState
    let theatre: MTLRenderPipelineState
    /// For bars and buttons over a picture.
    let overlay: MTLRenderPipelineState
    private let cache: CVMetalTextureCache

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "nx_vertex")
        descriptor.fragmentFunction = library.makeFunction(name: "nx_fragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &cache)
        let blankDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        descriptor.fragmentFunction = library.makeFunction(name: "nx_ambient")
        guard let ambient = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        descriptor.fragmentFunction = library.makeFunction(name: "nx_theatre")
        let theatreDescriptor = descriptor.copy() as! MTLRenderPipelineDescriptor
        descriptor.fragmentFunction = library.makeFunction(name: "nx_overlay")
        guard let overlay = try? device.makeRenderPipelineState(descriptor: descriptor),
              let theatre = try? device.makeRenderPipelineState(descriptor: theatreDescriptor),
              let cache, let blank = device.makeTexture(descriptor: blankDescriptor),
              let blankTable = TableBuilder.makeTexture(device: device, size: 1) else { return nil }
        self.ambient = ambient
        self.theatre = theatre
        self.overlay = overlay
        self.blankTable = blankTable
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.cache = cache
        self.blank = blank
    }

    func texture(from buffer: CVPixelBuffer) -> (CVMetalTexture, MTLTexture)? {
        var wrapper: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, buffer, nil, .bgra8Unorm,
            CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &wrapper)
        guard let wrapper, let texture = CVMetalTextureGetTexture(wrapper) else { return nil }
        return (wrapper, texture)
    }
}

/// Counts presented frames so the refresh rate shown is measured, not assumed.
final class FrameCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var start = 0.0
    private var count = 0

    func add(_ time: Double) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        if start == 0 { start = time }
        count += 1
        guard time - start >= 1 else { return nil }
        let rate = Int((Double(count - 1) / (time - start)).rounded())
        start = time
        count = 1
        return rate
    }
}

/// Apple's MetalFX spatial upscaler. It runs on every frame before the picture settings.
@MainActor
final class LiveUpscaler {
    private var output: MTLTexture?
    #if canImport(MetalFX) && !targetEnvironment(simulator)
    private var scaler: MTLFXSpatialScaler?
    #endif

    /// Nil when the video already has at least the display's resolution, or the GPU cannot do it.
    func enlarge(_ source: MTLTexture, to target: CGSize, device: MTLDevice, command: MTLCommandBuffer) -> MTLTexture? {
        let wanted = min(target.width / CGFloat(source.width), 4, 3840 / CGFloat(max(source.width, source.height)))
        guard wanted > 1.05 else { return nil }
        #if canImport(MetalFX) && !targetEnvironment(simulator)
        let width = Int((CGFloat(source.width) * wanted).rounded()), height = Int((CGFloat(source.height) * wanted).rounded())
        if scaler == nil || scaler?.inputWidth != source.width || scaler?.inputHeight != source.height
            || scaler?.outputWidth != width || scaler?.outputHeight != height {
            scaler = nil
            output = nil
            guard MTLFXSpatialScalerDescriptor.supportsDevice(device) else { return nil }
            let descriptor = MTLFXSpatialScalerDescriptor()
            descriptor.inputWidth = source.width
            descriptor.inputHeight = source.height
            descriptor.outputWidth = width
            descriptor.outputHeight = height
            descriptor.colorTextureFormat = source.pixelFormat
            descriptor.outputTextureFormat = .bgra8Unorm
            descriptor.colorProcessingMode = .perceptual
            guard let made = descriptor.makeSpatialScaler(device: device) else { return nil }
            let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                   height: height, mipmapped: false)
            texture.storageMode = .private
            texture.usage = made.outputTextureUsage.union(.shaderRead)
            output = device.makeTexture(descriptor: texture)
            scaler = made
        }
        guard let scaler, let output else { return nil }
        scaler.inputContentWidth = source.width
        scaler.inputContentHeight = source.height
        scaler.colorTexture = source
        scaler.outputTexture = output
        scaler.encode(commandBuffer: command)
        return output
        #else
        return nil
        #endif
    }
}

enum RenderRole {
    case phone, glasses
}

@MainActor
final class VideoRenderer: NSObject, MTKViewDelegate {
    private let role: RenderRole
    private let counter = FrameCounter()
    private let upscaler = LiveUpscaler()

    init(role: RenderRole) {
        self.role = role
        super.init()
    }

    static func makeView(delegate: VideoRenderer) -> MTKView {
        let view = MTKView(frame: .zero, device: MetalContext.shared?.device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.framebufferOnly = true
        view.autoResizeDrawable = delegate.role == .phone
        view.preferredFramesPerSecond = 60
        view.delegate = delegate
        return view
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard UIApplication.shared.applicationState != .background,
              let metal = MetalContext.shared,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let command = metal.queue.makeCommandBuffer() else { return }

        let surface = view.drawableSize
        let showsPattern = role == .glasses && AppModel.shared.testPattern != 0
        let frame = showsPattern ? nil : PlayerEngine.shared.currentFrame()
        let pair = frame.flatMap { metal.texture(from: $0) }
        // The upscaler has its own pass, so it comes before the drawing pass opens.
        let texture = pair.map { enlarged($0.1, surface: surface, device: metal.device, command: command) ?? $0.1 }
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }

        encoder.setRenderPipelineState(metal.pipeline)
        let squares = AppModel.shared.fringe.cellNumbers
        encoder.setFragmentBytes(squares, length: squares.count * MemoryLayout<Float>.stride, index: 2)
        encoder.setFragmentTexture(AppModel.shared.table.texture ?? metal.blankTable, index: 1)
        var retained: CVMetalTexture?
        if showsPattern {
            drawPattern(encoder, blank: metal.blank, surface: surface)
        } else if let buffer = frame, let pair, let texture {
            retained = pair.0
            // One view drives the analysis, so it is not done twice per frame.
            if role == .glasses || DisplayCoordinator.shared.content != .enhanced {
                SceneAnalyzer.shared.offer(buffer, rotation: PlayerEngine.shared.rotation, time: CACurrentMediaTime())
            }
            if wantsDepth {
                DepthEstimator.shared.offer(buffer, time: CACurrentMediaTime())
            }
            if AppModel.shared.shaderParams().faceDetail > 0 {
                FaceFinder.shared.offer(buffer, rotation: PlayerEngine.shared.rotation, time: CACurrentMediaTime())
            }
            drawVideo(encoder, texture: texture, surface: surface)
        }
        encoder.endEncoding()

        // Presentation times are not offered by the Simulator SDK.
        #if !targetEnvironment(simulator)
        if role == .glasses {
            let counter = self.counter
            drawable.addPresentedHandler { presented in
                guard presented.presentedTime > 0, let rate = counter.add(presented.presentedTime) else { return }
                Task { @MainActor in DisplayCoordinator.shared.report(framesPerSecond: rate) }
            }
        }
        #endif
        command.present(drawable)

        // The glasses set the processing level when they are showing video.
        let governs = role == .glasses || DisplayCoordinator.shared.content != .enhanced
        let budget = 1000.0 / Double(max(view.preferredFramesPerSecond, 1))
        let keep = retained
        command.addCompletedHandler { finished in
            withExtendedLifetime(keep) {}   // the texture must outlive the GPU work
            guard governs else { return }
            let milliseconds = (finished.gpuEndTime - finished.gpuStartTime) * 1000
            Task { @MainActor in
                AppModel.shared.recordFrame(gpuMilliseconds: milliseconds, budgetMilliseconds: budget)
            }
        }
        command.commit()
    }

    private func enlarged(_ source: MTLTexture, surface: CGSize, device: MTLDevice,
                          command: MTLCommandBuffer) -> MTLTexture? {
        let model = AppModel.shared
        let reports = role == .glasses || DisplayCoordinator.shared.content != .enhanced
        guard model.enhancementOn, model.superResolution, model.tier != .minimal, model.viewMode == .flat else {
            if reports { Task { @MainActor in AppModel.shared.reportUpscale("") } }
            return nil
        }
        let stereo = PlayerEngine.shared.video?.stereo ?? .mono
        let turned = PlayerEngine.shared.rotation % 2 != 0
        let upright = turned ? CGSize(width: source.height, height: source.width)
                             : CGSize(width: source.width, height: source.height)
        let content = squeezed(stereo.eyeSize(frame: upright), surface)
        let layout = ScreenGeometry.layout(content: content,
                                           surface: CGSize(width: surface.width / CGFloat(eyeCount), height: surface.height),
                                           settings: role == .glasses ? model.screen : ScreenSettings())
        guard content.width > 0 else { return nil }
        let scale = layout.picture.height / content.height
        let target = CGSize(width: CGFloat(source.width) * scale, height: CGFloat(source.height) * scale)
        let result = upscaler.enlarge(source, to: target, device: device, command: command)
        if reports {
            let text = result.map { "\(source.width)×\(source.height) → \($0.width)×\($0.height)" }
                ?? "\(source.width)×\(source.height)"
            Task { @MainActor in AppModel.shared.reportUpscale(text) }
        }
        return result
    }

    /// 2D-to-3D applies to flat videos shown on glasses that are in 3D mode.
    private var wantsDepth: Bool {
        role == .glasses && AppModel.shared.glassesStereoOutput && AppModel.shared.convert3D > 0
            && AppModel.shared.enhancementOn && (PlayerEngine.shared.video?.stereo ?? .mono) == .mono
            && AppModel.shared.viewMode == .flat && DepthEstimator.shared.available
    }

    /// In 3D mode a screen that did not become twice as wide is stretched by the glasses, so the picture is drawn narrower.
    private func squeezed(_ content: CGSize, _ surface: CGSize) -> CGSize {
        guard eyeCount == 2, surface.width < surface.height * 2.4 else { return content }
        return CGSize(width: content.width / 2, height: content.height)
    }

    private var eyeCount: Int {
        role == .glasses && AppModel.shared.glassesStereoOutput ? 2 : 1
    }

    private func drawPattern(_ encoder: MTLRenderCommandEncoder, blank: MTLTexture, surface: CGSize) {
        let model = AppModel.shared
        var params = model.shaderParams()
        params.pattern = Float(model.testPattern)
        params.compareMode = model.holdingOriginal ? 3 : 0
        if model.testPattern == 4 { params.lensEdge = 0 }   // the camera wants the bare lens
        let width = surface.width / CGFloat(eyeCount)
        var picture = blank
        if WritingCard.patterns.contains(model.testPattern) {
            // Writing is a picture like any other, but nothing except the lens correction may change it.
            params = model.shaderParams(plain: ColorAdjustments())
            params.useLUT = 0
            params.shiftX = 0
            params.shiftY = 0
            params.zoom = 0
            params.curvature = 0
            params.compareMode = model.holdingOriginal ? 3 : 0
            if let device = MetalContext.shared?.device,
               let card = WritingCard.shared.texture(width: Int(width), height: Int(surface.height),
                                                     dark: model.testPattern == 6, device: device) {
                picture = card
            }
            params.texelWidth = 1 / Float(picture.width)
            params.texelHeight = 1 / Float(picture.height)
        }
        encoder.setFragmentTexture(picture, index: 0)
        encoder.setFragmentTexture(blank, index: 2)
        for eye in 0..<eyeCount {
            let rect = CGRect(x: CGFloat(eye) * width, y: 0, width: width, height: surface.height)
            params.lensCenterX = Float(rect.midX)
            params.lensCenterY = Float(rect.midY)
            params.lensHalfWidth = Float(width / 2)
            draw(encoder, rect: rect, clip: rect, surface: surface, params: params)
        }
    }

    private static func floats(_ r: CGRect) -> (Float, Float, Float, Float) {
        (Float(r.minX), Float(r.minY), Float(r.width), Float(r.height))
    }

    private func drawVideo(_ encoder: MTLRenderCommandEncoder, texture: MTLTexture, surface: CGSize) {
        guard let metal = MetalContext.shared else { return }
        let model = AppModel.shared
        let player = PlayerEngine.shared
        let stereo = player.video?.stereo ?? .mono
        let rotation = player.rotation
        let upright = rotation % 2 == 0
            ? CGSize(width: texture.width, height: texture.height)
            : CGSize(width: texture.height, height: texture.width)
        let content = model.viewMode == .flat ? squeezed(stereo.eyeSize(frame: upright), surface) : stereo.eyeSize(frame: upright)
        let eyeSurface = CGSize(width: surface.width / CGFloat(eyeCount), height: surface.height)
        let settings = role == .glasses ? model.screen : ScreenSettings()
        let layout = ScreenGeometry.layout(content: content, surface: eyeSurface, settings: settings)

        var params = model.shaderParams()
        if role == .phone { params.lensEdge = 0 }   // the iPhone's own screen has no lens
        params.stereo = Float(stereo.rawValue)
        params.rotation = Float(rotation)
        params.texelWidth = 1 / Float(texture.width)
        params.texelHeight = 1 / Float(texture.height)
        params.time = Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 600))
        if params.faceDetail > 0 && stereo == .mono {
            let faces = FaceFinder.shared.faces
            params.faceCount = Float(faces.count)
            if faces.count > 0 { (params.face0X, params.face0Y, params.face0W, params.face0H) = Self.floats(faces[0]) }
            if faces.count > 1 { (params.face1X, params.face1Y, params.face1W, params.face1H) = Self.floats(faces[1]) }
            if faces.count > 2 { (params.face2X, params.face2Y, params.face2W, params.face2H) = Self.floats(faces[2]) }
        }
        encoder.setFragmentTexture(texture, index: 0)
        if wantsDepth, let depth = DepthEstimator.shared.currentTexture(device: metal.device) {
            encoder.setFragmentTexture(depth, index: 2)
            params.depth3D = model.convert3D
        } else {
            encoder.setFragmentTexture(metal.blank, index: 2)
        }

        if model.viewMode != .flat {
            drawSpace(encoder, content: content, surface: surface, params: params)
            return
        }

        for eye in 0..<eyeCount {
            let shift = CGFloat(eye) * eyeSurface.width
            let eyeRect = CGRect(x: shift, y: 0, width: eyeSurface.width, height: eyeSurface.height)
            params.eye = Float(eye)
            params.lensCenterX = Float(eyeRect.midX)
            params.lensCenterY = Float(eyeRect.midY)
            params.lensHalfWidth = Float(eyeRect.width / 2)
            let clip = layout.screen.offsetBy(dx: shift, dy: 0).intersection(eyeRect)
            if params.ambient > 0 && role == .glasses {
                var glow = params
                let visible = layout.picture.intersection(layout.screen)
                glow.screenX = Float(visible.minX)
                glow.screenY = Float(visible.minY)
                glow.screenW = Float(visible.width)
                glow.screenH = Float(visible.height)
                encoder.setRenderPipelineState(metal.ambient)
                draw(encoder, rect: eyeRect, clip: eyeRect, surface: surface, params: glow)
                encoder.setRenderPipelineState(metal.pipeline)
                let squares = AppModel.shared.fringe.cellNumbers
                encoder.setFragmentBytes(squares, length: squares.count * MemoryLayout<Float>.stride, index: 2)
            }

            if model.compare == .sideBySide && !model.holdingOriginal {
                let half = CGSize(width: clip.width / 2, height: clip.height)
                let inner = ScreenGeometry.layout(content: content, surface: half, settings: ScreenSettings()).picture
                for side in 0..<2 {
                    var sideParams = params
                    sideParams.compareMode = side == 0 ? 3 : 0
                    let rect = inner.offsetBy(dx: clip.minX + CGFloat(side) * half.width, dy: clip.minY)
                    draw(encoder, rect: rect, clip: clip, surface: surface, params: sideParams)
                }
            } else {
                draw(encoder, rect: layout.picture.offsetBy(dx: shift, dy: 0), clip: clip,
                     surface: surface, params: params)
            }
        }
    }

    /// The theatre room or the 360 sphere, drawn over the whole of each eye.
    private func drawSpace(_ encoder: MTLRenderCommandEncoder, content: CGSize, surface: CGSize, params: NXParams) {
        guard let metal = MetalContext.shared else { return }
        let model = AppModel.shared
        let settings = model.space
        let look = MotionLook.shared.look
        let mode = model.viewMode
        let width = surface.width / CGFloat(eyeCount)

        var space = NXSpace()
        space.mode = Float(mode.rawValue)
        space.environment = Float(settings.room.rawValue)
        space.yaw = Float(look.yaw)
        space.pitch = Float(look.pitch)
        // A sphere gets a wider window than the room, so more of the scene is visible.
        let degrees = mode == .theatre ? settings.viewDegrees : 80
        space.tanHalfFov = Float(tan(degrees * .pi / 360))
        space.viewAspect = Float(width / max(surface.height, 1))
        space.screenAngle = Float(settings.screenDegrees * .pi / 180)
        space.screenAspect = Float(content.width / max(content.height, 1))
        space.curve = Float(settings.curve)
        space.lift = Float(settings.lift)
        space.time = params.time

        encoder.setRenderPipelineState(metal.theatre)
        let squares = AppModel.shared.fringe.cellNumbers
        encoder.setFragmentBytes(squares, length: squares.count * MemoryLayout<Float>.stride, index: 2)
        encoder.setFragmentBytes(&space, length: MemoryLayout<NXSpace>.stride, index: 1)
        for eye in 0..<eyeCount {
            var eyeParams = params
            eyeParams.eye = Float(eye)
            let rect = CGRect(x: CGFloat(eye) * width, y: 0, width: width, height: surface.height)
            eyeParams.lensCenterX = Float(rect.midX)
            eyeParams.lensCenterY = Float(rect.midY)
            eyeParams.lensHalfWidth = Float(width / 2)
            draw(encoder, rect: rect, clip: rect, surface: surface, params: eyeParams)
        }
    }

    private func draw(_ encoder: MTLRenderCommandEncoder, rect: CGRect, clip: CGRect,
                      surface: CGSize, params: NXParams) {
        guard !clip.isNull, rect.width >= 1, rect.height >= 1 else { return }
        let visible = clip.intersection(rect).intersection(CGRect(origin: .zero, size: surface))
        guard !visible.isNull else { return }
        let x = max(Int(visible.minX.rounded(.down)), 0)
        let y = max(Int(visible.minY.rounded(.down)), 0)
        let width = min(Int(visible.maxX.rounded(.up)), Int(surface.width)) - x
        let height = min(Int(visible.maxY.rounded(.up)), Int(surface.height)) - y
        guard width > 0, height > 0 else { return }

        var values = params
        values.viewportWidth = Float(rect.width)
        values.viewportHeight = Float(rect.height)
        encoder.setViewport(MTLViewport(originX: Double(rect.minX), originY: Double(rect.minY),
                                        width: Double(rect.width), height: Double(rect.height),
                                        znear: 0, zfar: 1))
        encoder.setScissorRect(MTLScissorRect(x: x, y: y, width: width, height: height))
        encoder.setFragmentBytes(&values, length: MemoryLayout<NXParams>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
}

struct MetalVideoView: UIViewRepresentable {
    func makeCoordinator() -> VideoRenderer { VideoRenderer(role: .phone) }

    func makeUIView(context: Context) -> MTKView { VideoRenderer.makeView(delegate: context.coordinator) }

    func updateUIView(_ view: MTKView, context: Context) {}
}

final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// The system player: keeps HDR and plays protected files, with no processing.
struct SystemVideoView: UIViewRepresentable {
    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.playerLayer.player = PlayerEngine.shared.player
        return view
    }

    func updateUIView(_ view: PlayerLayerUIView, context: Context) {}
}
