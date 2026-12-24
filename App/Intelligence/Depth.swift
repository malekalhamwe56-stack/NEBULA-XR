import CoreGraphics
import CoreML
import CoreVideo
import Foundation
import Metal
import NebulaCore
@preconcurrency import Vision

/// Estimates depth for 2D-to-3D with Depth Anything V2 Small (Apple's Core ML conversion,
/// Apache-2.0), on the iPhone, a few times a second. The model is added to the app when it is built.
final class DepthEstimator: @unchecked Sendable {
    static let shared = DepthEstimator()

    private let model: VNCoreMLModel?
    private let queue = DispatchQueue(label: "nebula.depth", qos: .userInitiated)
    private let lock = NSLock()
    private var busy = false
    private var last = 0.0
    private var latest: (values: [UInt8], width: Int, height: Int, version: Int)?
    /// The last map for a web video. On the queue only.
    private var webMap: DepthMap?
    // Main thread only.
    private var texture: MTLTexture?
    private var textureVersion = -1

    var available: Bool { model != nil }

    private init() {
        let configuration = MLModelConfiguration()
        // Not on the GPU: that one is busy drawing the video.
        configuration.computeUnits = .cpuAndNeuralEngine
        if let url = Bundle.main.url(forResource: "DepthAnythingV2SmallF16", withExtension: "mlmodelc"),
           let loaded = try? MLModel(contentsOf: url, configuration: configuration) {
            model = try? VNCoreMLModel(for: loaded)
        } else {
            model = nil
        }
    }

    /// Depth for one small picture (RGBA) from a web page, at half the model's size. Nil when busy or not possible.
    func estimate(pixels: Data, width: Int, height: Int) async -> (values: Data, width: Int, height: Int)? {
        guard let model, pixels.count == width * height * 4,
              let provider = CGDataProvider(data: pixels as CFData),
              let picture = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent),
              claim() else { return nil }
        return await withCheckedContinuation { done in
            queue.async {
                defer { self.release() }
                let request = VNCoreMLRequest(model: model)
                request.imageCropAndScaleOption = .scaleFill
                try? VNImageRequestHandler(cgImage: picture).perform([request])
                guard let result = (request.results?.first as? VNPixelBufferObservation)?.pixelBuffer,
                      let map = self.prepared(result, after: self.webMap) else {
                    done.resume(returning: nil)
                    return
                }
                self.webMap = map
                done.resume(returning: (Data(map.values), map.width, map.height))
            }
        }
    }

    /// Half size, softened so that nothing tears, and steady over time. On the queue only.
    private func prepared(_ result: CVPixelBuffer, after old: DepthMap?) -> DepthMap? {
        guard let map = Self.normalised(result) else { return nil }
        let width = map.width / 2, height = map.height / 2
        var small = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width { small[y * width + x] = map.values[y * 2 * map.width + x * 2] }
        }
        return DepthMap(values: small, width: width, height: height).smoothed().following(old)
    }

    private func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if busy { return false }
        busy = true
        return true
    }

    private func release() {
        lock.lock()
        busy = false
        lock.unlock()
    }

    func offer(_ buffer: CVPixelBuffer, time: Double) {
        guard let model else { return }
        lock.lock()
        if busy || time - last < 0.15 {
            lock.unlock()
            return
        }
        busy = true
        last = time
        lock.unlock()
        nonisolated(unsafe) let frame = buffer
        queue.async {
            defer {
                self.lock.lock()
                self.busy = false
                self.lock.unlock()
            }
            let request = VNCoreMLRequest(model: model)
            request.imageCropAndScaleOption = .scaleFill
            try? VNImageRequestHandler(cvPixelBuffer: frame).perform([request])
            guard let result = (request.results?.first as? VNPixelBufferObservation)?.pixelBuffer else { return }
            self.lock.lock()
            let old = self.latest
            self.lock.unlock()
            guard let map = self.prepared(result, after: old.map {
                DepthMap(values: $0.values, width: $0.width, height: $0.height)
            }) else { return }
            self.lock.lock()
            self.latest = (map.values, map.width, map.height, (old?.version ?? 0) + 1)
            self.lock.unlock()
        }
    }

    /// Relative depth stretched to 0...255, with 255 the nearest.
    private static func normalised(_ buffer: CVPixelBuffer) -> (values: [UInt8], width: Int, height: Int)? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        var raw = [Float](repeating: 0, count: width * height)
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_OneComponent16Half, kCVPixelFormatType_DepthFloat16, kCVPixelFormatType_DisparityFloat16:
            for y in 0..<height {
                let line = (base + y * row).assumingMemoryBound(to: Float16.self)
                for x in 0..<width { raw[y * width + x] = Float(line[x]) }
            }
        case kCVPixelFormatType_OneComponent32Float, kCVPixelFormatType_DepthFloat32, kCVPixelFormatType_DisparityFloat32:
            for y in 0..<height {
                let line = (base + y * row).assumingMemoryBound(to: Float.self)
                for x in 0..<width { raw[y * width + x] = line[x] }
            }
        case kCVPixelFormatType_OneComponent8:
            for y in 0..<height {
                let line = (base + y * row).assumingMemoryBound(to: UInt8.self)
                for x in 0..<width { raw[y * width + x] = Float(line[x]) }
            }
        default:
            return nil
        }
        // A few odd points must not decide the range, or the depth would jump from frame to frame.
        let some = stride(from: 0, to: raw.count, by: 37).map { raw[$0] }.filter(\.isFinite).sorted()
        guard some.count > 50 else { return nil }
        let low = some[some.count / 50], high = some[some.count - 1 - some.count / 50]
        guard high > low else { return nil }
        let scale = 255 / (high - low)
        return (raw.map { $0.isFinite ? UInt8(min(max(($0 - low) * scale, 0), 255)) : 0 }, width, height)
    }

    /// The newest depth map as a texture, for the renderer. Call on the main thread.
    func currentTexture(device: MTLDevice) -> MTLTexture? {
        lock.lock()
        let map = latest
        lock.unlock()
        guard let map else { return nil }
        if map.version != textureVersion {
            if texture?.width != map.width || texture?.height != map.height {
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .r8Unorm, width: map.width, height: map.height, mipmapped: false)
                texture = device.makeTexture(descriptor: descriptor)
            }
            map.values.withUnsafeBytes { bytes in
                texture?.replace(region: MTLRegionMake2D(0, 0, map.width, map.height), mipmapLevel: 0,
                                 withBytes: bytes.baseAddress!, bytesPerRow: map.width)
            }
            textureVersion = map.version
        }
        return texture
    }

    func reset() {
        lock.lock()
        latest = nil
        lock.unlock()
    }
}
