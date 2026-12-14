import Combine
import CoreVideo
import Foundation
import NebulaCore
import Vision

/// Watches frames of local video: names the scene, drives the auto director and
/// measures camera shake. Never runs on protected video.
@MainActor
final class SceneAnalyzer: ObservableObject {
    static let shared = SceneAnalyzer()

    @Published var autoDirector = false { didSet { if !autoDirector { target = [:] } } }
    @Published var stabilise = false { didSet { resetStabiliser() } }
    @Published private(set) var scene = SceneKind.neutral
    @Published private(set) var suggestion: String?

    private(set) var offsets: [AdjustmentKey: Float] = [:]
    /// Shift of the stored frame, as a fraction of its size, that cancels shake.
    private(set) var shift = CGPoint.zero

    private var target: [AdjustmentKey: Float] = [:]
    private var memory = Storage.load(PresetMemory.self, "presets.json") ?? PresetMemory()
    private let meter = FrameMeter()
    private var lastMeasure = 0.0

    func offer(_ buffer: CVPixelBuffer, rotation: Int, time: Double) {
        if autoDirector || !offsets.isEmpty {
            offsets = SceneDirector.blend(offsets, toward: target, amount: 0.04)
        }
        if stabilise { meter.track(buffer) { [weak self] value in Task { @MainActor in self?.shift = value } } }
        guard time - lastMeasure > 1.5 else { return }
        lastMeasure = time
        meter.measure(buffer) { [weak self] stats in Task { @MainActor in self?.accept(stats) } }
    }

    private func accept(_ stats: SceneStats) {
        let kind = SceneDirector.kind(of: stats)
        if kind != scene { scene = kind }
        target = autoDirector ? SceneDirector.offsets(for: kind, stats: stats) : [:]
        let next = memory.suggestion(for: kind)
        if next != suggestion { suggestion = next }
    }

    func picked(profile id: String) {
        guard PlayerEngine.shared.video != nil else { return }
        memory.record(profile: id, scene: scene)
        Storage.save(memory, "presets.json")
    }

    func forgetPreferences() {
        memory = PresetMemory()
        suggestion = nil
        Storage.save(memory, "presets.json")
    }

    func resetStabiliser() {
        shift = .zero
        meter.reset()
    }
}

/// Image measurements on a background queue.
final class FrameMeter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "nebula.scene", qos: .utility)
    private let tracking = DispatchQueue(label: "nebula.stabiliser", qos: .userInitiated)
    private let lock = NSLock()
    private var measuring = false
    private var busyTracking = false
    // Used only on the tracking queue.
    private var previous: CVPixelBuffer?
    private var path = CGPoint.zero
    private var smooth = CGPoint.zero

    private func claim(_ flag: ReferenceWritableKeyPath<FrameMeter, Bool>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if self[keyPath: flag] { return false }
        self[keyPath: flag] = true
        return true
    }

    private func release(_ flag: ReferenceWritableKeyPath<FrameMeter, Bool>) {
        lock.lock()
        self[keyPath: flag] = false
        lock.unlock()
    }

    func reset() {
        tracking.async {
            self.previous = nil
            self.path = .zero
            self.smooth = .zero
        }
    }

    func measure(_ buffer: CVPixelBuffer, done: @escaping @Sendable (SceneStats) -> Void) {
        guard claim(\.measuring) else { return }
        nonisolated(unsafe) let frame = buffer
        queue.async {
            defer { self.release(\.measuring) }
            let (mean, spread) = Self.brightness(frame)
            let classify = VNClassifyImageRequest()
            let faces = VNDetectFaceRectanglesRequest()
            try? VNImageRequestHandler(cvPixelBuffer: frame).perform([classify, faces])
            let labels = (classify.results ?? []).filter { $0.confidence > 0.2 }
                .sorted { $0.confidence > $1.confidence }.prefix(8).map(\.identifier)
            done(SceneStats(luminance: mean, spread: spread, faces: faces.results?.count ?? 0, labels: Array(labels)))
        }
    }

    /// Mean and standard deviation of luminance over a coarse grid of a BGRA frame.
    private static func brightness(_ buffer: CVPixelBuffer) -> (Float, Float) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return (0.5, 0.2) }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var sum: Float = 0, squares: Float = 0, count: Float = 0
        for gridY in 0..<27 {
            for gridX in 0..<48 {
                let p = bytes + (gridY * height / 27) * row + (gridX * width / 48) * 4
                let y = (0.0722 * Float(p[0]) + 0.7152 * Float(p[1]) + 0.2126 * Float(p[2])) / 255
                sum += y
                squares += y * y
                count += 1
            }
        }
        let mean = sum / count
        return (mean, max(squares / count - mean * mean, 0).squareRoot())
    }

    func track(_ buffer: CVPixelBuffer, done: @escaping @Sendable (CGPoint) -> Void) {
        guard claim(\.busyTracking) else { return }
        nonisolated(unsafe) let frame = buffer
        tracking.async {
            defer { self.release(\.busyTracking) }
            guard let last = self.previous else {
                self.previous = frame
                return
            }
            if last === frame { return }
            self.previous = frame
            let request = VNTranslationalImageRegistrationRequest(targetedCVPixelBuffer: last)
            try? VNImageRequestHandler(cvPixelBuffer: frame).perform([request])
            guard let found = request.results?.first as? VNImageTranslationAlignmentObservation else { return }
            let width = CGFloat(CVPixelBufferGetWidth(frame)), height = CGFloat(CVPixelBufferGetHeight(frame))
            let move = found.alignmentTransform
            // A large jump is a cut, not shake.
            if abs(move.tx) > width * 0.08 || abs(move.ty) > height * 0.08 {
                self.path = .zero
                self.smooth = .zero
                done(.zero)
                return
            }
            self.path.x += move.tx
            self.path.y += move.ty
            self.smooth.x += (self.path.x - self.smooth.x) * 0.1
            self.smooth.y += (self.path.y - self.smooth.y) * 0.1
            let limit: CGFloat = 0.025
            done(CGPoint(x: min(max((self.path.x - self.smooth.x) / width, -limit), limit),
                         y: min(max(-(self.path.y - self.smooth.y) / height, -limit), limit)))
        }
    }
}
