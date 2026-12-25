import AVFoundation
import NebulaCore
import UIKit

/// The back camera, held against a lens of the glasses. It sets its own light so that the discs are neither
/// too dark nor burnt out, and hands every picture to the meter. Nothing is stored.
final class LensCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "nebula.lens-camera", qos: .userInitiated)
    private let handler: @Sendable (FringeMeter.Reading) -> Void
    // Used only on `queue`.
    private var device: AVCaptureDevice?
    private var light = 0.25   // share of the exposure range that is used
    private var wait = 0
    private var tall = ChannelCorrection.height

    init(handler: @escaping @Sendable (FringeMeter.Reading) -> Void) {
        self.handler = handler
    }

    /// The height is half the picture's, in half screen widths.
    func start(tall: Float) {
        queue.async {
            self.tall = tall
            self.begin()
        }
    }

    func stop() {
        queue.async { self.session.stopRunning() }
    }

    private func begin() {
        guard device == nil else {
            session.startRunning()
            return
        }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera) else { return }
        session.beginConfiguration()
        session.sessionPreset = session.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .high
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: queue)
        if session.canAddInput(input) { session.addInput(input) }
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        device = camera
        if (try? camera.lockForConfiguration()) != nil {
            // The picture in the glasses looks metres away.
            if camera.isAutoFocusRangeRestrictionSupported { camera.autoFocusRangeRestriction = .far }
            if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
            camera.unlockForConfiguration()
        }
        expose()
        session.startRunning()
    }

    /// A thirtieth of a second at most, so that the flicker of the displays evens out.
    private func expose() {
        guard let device, device.isExposureModeSupported(.custom), (try? device.lockForConfiguration()) != nil else { return }
        let format = device.activeFormat
        let lowest = Double(format.minISO), highest = min(Double(format.maxISO), 1600)
        let whole = 1.0 / 30
        // The lower half of the range changes the time, the upper half the sensitivity.
        let seconds = light < 0.5 ? whole * pow(2, (light - 0.5) * 12) : whole
        let iso = light < 0.5 ? lowest : lowest * pow(highest / lowest, (light - 0.5) * 2)
        let time = CMTimeClampToRange(CMTime(seconds: seconds, preferredTimescale: 1_000_000),
                                      range: CMTimeRange(start: format.minExposureDuration, end: format.maxExposureDuration))
        device.setExposureModeCustom(duration: time, iso: Float(min(max(iso, lowest), highest)), completionHandler: nil)
        device.unlockForConfiguration()
        wait = 4   // the change takes a few pictures to arrive
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        if wait > 0 {
            wait -= 1
            return
        }
        guard let image = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(image) else { return }
        let reading = FringeMeter.read(base.assumingMemoryBound(to: UInt8.self), width: CVPixelBufferGetWidth(image),
                                       height: CVPixelBufferGetHeight(image), rowBytes: CVPixelBufferGetBytesPerRow(image), tall: tall)
        let before = light
        if reading.peak > 225 { light = max(light - 0.05, 0) }
        if reading.peak < 130 { light = min(light + (reading.peak < 60 ? 0.08 : 0.04), 1) }
        if light != before { expose() }
        handler(reading)
    }
}

/// Collects readings until there are enough, for one lens after the other.
@MainActor
final class LensMeter: ObservableObject {
    enum Eye: Int, CaseIterable { case left, right }
    static let needed = 12

    @Published private(set) var hint = FringeMeter.Outcome.dark
    @Published private(set) var progress = 0
    @Published private(set) var running: Eye?
    @Published private(set) var results: [Eye: [FringeCell]] = [:]
    @Published private(set) var refused = false
    /// The values were on while measuring, so the results are what is left over.
    @Published private(set) var checking = false

    private var readings: [[FringeCell]] = []
    private(set) lazy var camera = LensCamera { reading in
        Task { @MainActor [weak self] in self?.received(reading) }
    }

    func open() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            refused = true
            return
        }
        camera.start(tall: DisplayCoordinator.shared.tall)
    }

    func close() { camera.stop() }

    func measure(_ eye: Eye) {
        readings = []
        progress = 0
        running = eye
    }

    /// Starts over, with or without the correction on the glasses.
    func begin(checking: Bool) {
        self.checking = checking
        results = [:]
        readings = []
        progress = 0
        running = nil
    }

    private func received(_ reading: FringeMeter.Reading) {
        if hint != reading.outcome { hint = reading.outcome }
        guard let running, case .measured(let cells) = reading.outcome else { return }
        readings.append(cells)
        progress = readings.count
        guard readings.count >= Self.needed else { return }
        results[running] = FringeMeter.middle(readings)
        self.running = nil
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// Both lenses get the same picture, so the mean of the two is the best for both.
    var spread: [FringeCell]? {
        let all = Array(results.values)
        guard let first = all.first else { return nil }
        guard all.count == 2 else { return first }
        return zip(all[0], all[1]).map {
            FringeCell(blueX: ($0.blueX + $1.blueX) / 2, blueY: ($0.blueY + $1.blueY) / 2,
                       redX: ($0.redX + $1.redX) / 2, redY: ($0.redY + $1.redY) / 2)
        }
    }
}
