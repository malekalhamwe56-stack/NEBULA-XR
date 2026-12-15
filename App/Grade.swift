import CoreVideo
import Foundation
import Metal
import NebulaCore
import Vision

/// Holds the colour table texture, rebuilt off the main thread when grading changes.
@MainActor
final class TableBuilder {
    nonisolated static let size = 33
    private(set) var texture: MTLTexture?
    private var generation = 0

    func rebuild(grade: ColorGrade, lut: CubeLUT?, amount: Float) {
        generation += 1
        let wanted = generation
        guard !grade.isNeutral || lut != nil else {
            texture = nil
            return
        }
        Task.detached(priority: .userInitiated) {
            let values = grade.bake(size: TableBuilder.size, lut: lut, lutAmount: amount)
            let halves = values.map { SIMD4<Float16>(Float16($0.x), Float16($0.y), Float16($0.z), 1) }
            await MainActor.run { self.upload(halves, generation: wanted) }
        }
    }

    private func upload(_ halves: [SIMD4<Float16>], generation wanted: Int) {
        guard wanted == generation, let device = MetalContext.shared?.device,
              let next = Self.makeTexture(device: device, size: Self.size) else { return }
        halves.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            let row = Self.size * MemoryLayout<SIMD4<Float16>>.stride
            next.replace(region: MTLRegionMake3D(0, 0, 0, Self.size, Self.size, Self.size),
                         mipmapLevel: 0, slice: 0, withBytes: base,
                         bytesPerRow: row, bytesPerImage: row * Self.size)
        }
        texture = next
    }

    static func makeTexture(device: MTLDevice, size: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .rgba16Float
        descriptor.width = size
        descriptor.height = size
        descriptor.depth = size
        return device.makeTexture(descriptor: descriptor)
    }
}

/// Finds faces a few times a second so sharpening can favour them.
final class FaceFinder: @unchecked Sendable {
    static let shared = FaceFinder()

    private let queue = DispatchQueue(label: "nebula.faces", qos: .utility)
    private let lock = NSLock()
    private var boxes: [CGRect] = []
    private var busy = false
    private var last = 0.0

    /// Face rectangles in upright picture coordinates, origin top left.
    var faces: [CGRect] {
        lock.lock()
        defer { lock.unlock() }
        return boxes
    }

    func offer(_ buffer: CVPixelBuffer, rotation: Int, time: Double) {
        lock.lock()
        let due = !busy && time - last > 0.2
        if due {
            busy = true
            last = time
        }
        lock.unlock()
        guard due else { return }
        let orientation: CGImagePropertyOrientation
        switch rotation {
        case 1: orientation = .right
        case 2: orientation = .down
        case 3: orientation = .left
        default: orientation = .up
        }
        nonisolated(unsafe) let frame = buffer
        queue.async {
            let request = VNDetectFaceRectanglesRequest()
            try? VNImageRequestHandler(cvPixelBuffer: frame, orientation: orientation).perform([request])
            let found = (request.results ?? []).prefix(3).map { result -> CGRect in
                let box = result.boundingBox
                return CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            }
            self.lock.lock()
            self.boxes = Array(found)
            self.busy = false
            self.lock.unlock()
        }
    }
}
