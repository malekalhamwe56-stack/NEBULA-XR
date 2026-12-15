import AVFoundation
import Combine
import Foundation
import NebulaCore
import UIKit
import VideoToolbox

/// Makes an improved copy of a library video with Apple's VideoToolbox frame processors:
/// temporal noise reduction, a doubled frame rate and super resolution. Runs on the iPhone.
@MainActor
final class Remaster: ObservableObject {
    static let shared = Remaster()

    struct Options: Equatable {
        var denoise = true
        var strength: Float = 0.5
        var doubleRate = false
        var upscale = true
    }

    @Published var options = Options()
    @Published private(set) var progress: Double?
    /// A localisation key describing the last result.
    @Published private(set) var status = ""

    private var job: Task<Void, Never>?

    // The frame processors do not exist in the Simulator.
    #if targetEnvironment(simulator)
    static let denoiseSupported = false
    static let interpolationSupported = false
    static let upscaleSupported = false
    #else
    static var denoiseSupported: Bool { VTTemporalNoiseFilterConfiguration.isSupported }
    static var interpolationSupported: Bool { VTLowLatencyFrameInterpolationConfiguration.isSupported }
    static var upscaleSupported: Bool { VTLowLatencySuperResolutionScalerConfiguration.isSupported }
    #endif

    func start(_ video: LibraryVideo) {
        guard progress == nil else { return }
        let wanted = options
        guard wanted.denoise || wanted.doubleRate || wanted.upscale else { return }
        #if targetEnvironment(simulator)
        status = "This iPhone does not support that processing"
        #else
        progress = 0
        status = "Processing"
        UIApplication.shared.isIdleTimerDisabled = true
        let source = LibraryStore.shared.url(for: video)
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        job = Task {
            let worker = RemasterWorker(source: source, output: output, options: wanted) { value in
                Task { @MainActor in if Remaster.shared.progress != nil { Remaster.shared.progress = value } }
            }
            let result = await Task.detached(priority: .userInitiated) { await worker.run() }.value
            UIApplication.shared.isIdleTimerDisabled = false
            progress = nil
            switch result {
            case .finished:
                let suffix = String(localized: "Enhanced")
                _ = try? await LibraryStore.shared.adopt(output, title: "\(video.title) (\(suffix))")
                status = "The enhanced copy was added to your library"
            case .cancelled:
                status = ""
            case .failed(let key):
                status = key
            }
            try? FileManager.default.removeItem(at: output)
        }
        #endif
    }

    func cancel() {
        job?.cancel()
    }
}

#if !targetEnvironment(simulator)
enum RemasterResult: Sendable {
    case finished, cancelled
    case failed(String)
}

private struct TimedBuffer {
    let buffer: CVPixelBuffer
    let time: CMTime
}

private struct StageError: Error {
    let key: String
}

/// All the work, off the main thread. One instance per job.
final class RemasterWorker: @unchecked Sendable {
    private let source: URL
    private let output: URL
    private let options: Remaster.Options
    private let report: @Sendable (Double) -> Void

    init(source: URL, output: URL, options: Remaster.Options, report: @escaping @Sendable (Double) -> Void) {
        self.source = source
        self.output = output
        self.options = options
        self.report = report
    }

    func run() async -> RemasterResult {
        do {
            try await work()
            return .finished
        } catch is CancellationError {
            return .cancelled
        } catch let error as StageError {
            return .failed(error.key)
        } catch {
            return .failed("Processing failed")
        }
    }

    private func work() async throws {
        let asset = AVURLAsset(url: source)
        if try await asset.load(.hasProtectedContent) { throw StageError(key: "Protected videos cannot be processed") }
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw StageError(key: "The video could not be read")
        }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let duration = try await asset.load(.duration).seconds
        let width = Int(natural.width), height = Int(natural.height)

        // Each stage is optional; the frames pass through those that are on.
        var denoise: Denoiser?
        if options.denoise {
            guard VTTemporalNoiseFilterConfiguration.isSupported else { throw StageError(key: "This iPhone does not support that processing") }
            denoise = try Denoiser(width: width, height: height, strength: options.strength)
        }
        var interpolate: Interpolator?
        if options.doubleRate {
            guard VTLowLatencyFrameInterpolationConfiguration.isSupported else { throw StageError(key: "This iPhone does not support that processing") }
            interpolate = try Interpolator(width: width, height: height)
        }
        var upscale: Upscaler?
        if options.upscale {
            guard VTLowLatencySuperResolutionScalerConfiguration.isSupported else { throw StageError(key: "This iPhone does not support that processing") }
            guard let largest = VTLowLatencySuperResolutionScalerConfiguration.maximumDimensions,
                  width * 2 <= Int(largest.width) && height * 2 <= Int(largest.height) else {
                throw StageError(key: "This video is already too large to upscale")
            }
            upscale = try Upscaler(width: width, height: height)
        }
        let outWidth = upscale == nil ? width : width * 2
        let outHeight = upscale == nil ? height : height * 2

        // Reader
        let reader = try AVAssetReader(asset: asset)
        let videoOut = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
        ])
        videoOut.alwaysCopiesSampleData = false
        reader.add(videoOut)
        let audioTrack = try await asset.loadTracks(withMediaType: .audio).first
        var audioOut: AVAssetReaderTrackOutput?
        if let audioTrack {
            let out = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
            if reader.canAdd(out) {
                reader.add(out)
                audioOut = out
            }
        }

        // Writer
        try? FileManager.default.removeItem(at: output)
        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: outWidth,
            AVVideoHeightKey: outHeight,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: outWidth * outHeight * 6]
        ])
        videoIn.transform = transform
        videoIn.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: nil)
        writer.add(videoIn)
        var audioIn: AVAssetWriterInput?
        if let audioTrack, audioOut != nil {
            let hint = try await audioTrack.load(.formatDescriptions).first
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: hint)
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                audioIn = input
            }
        }

        guard reader.startReading(), writer.startWriting() else { throw StageError(key: "Processing failed") }
        writer.startSession(atSourceTime: .zero)

        func write(_ frame: TimedBuffer) async throws {
            var result = frame
            if let upscale { result = try await upscale.process(result) }
            while !videoIn.isReadyForMoreMediaData {
                try Task.checkCancellation()
                try await Task.sleep(for: .milliseconds(5))
            }
            guard adaptor.append(result.buffer, withPresentationTime: result.time) else {
                throw StageError(key: "Processing failed")
            }
        }

        func afterDenoise(_ frame: TimedBuffer) async throws {
            if let interpolate {
                for out in try await interpolate.process(frame) { try await write(out) }
            } else {
                try await write(frame)
            }
        }

        do {
            while let sample = videoOut.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                let frame = TimedBuffer(buffer: buffer, time: CMSampleBufferGetPresentationTimeStamp(sample))
                if let denoise {
                    for out in try await denoise.push(frame) { try await afterDenoise(out) }
                } else {
                    try await afterDenoise(frame)
                }
                if duration > 0 { report(min(frame.time.seconds / duration, 1) * 0.97) }
            }
            if let denoise {
                for out in try await denoise.finish() { try await afterDenoise(out) }
            }
            videoIn.markAsFinished()

            if let audioOut, let audioIn {
                while let sample = audioOut.copyNextSampleBuffer() {
                    try Task.checkCancellation()
                    while !audioIn.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
                    audioIn.append(sample)
                }
                audioIn.markAsFinished()
            }
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            denoise?.end()
            interpolate?.end()
            upscale?.end()
            throw error
        }
        denoise?.end()
        interpolate?.end()
        upscale?.end()
        guard reader.status == .completed else { throw StageError(key: "The video could not be read") }
        await writer.finishWriting()
        guard writer.status == .completed else { throw StageError(key: "Processing failed") }
        report(1)
    }
}

// MARK: Stages

/// Runs one VideoToolbox request and waits for it.
private func perform(_ processor: VTFrameProcessor, _ parameters: any VTFrameProcessorParameters) async throws {
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
        processor.process(parameters: parameters) { _, error in
            if let error {
                continuation.resume(throwing: error)
            } else {
                continuation.resume()
            }
        }
    }
}

/// Destination buffers in the format a processor wants.
private final class BufferMaker {
    private var pool: CVPixelBufferPool?

    init(attributes: [String: Any], width: Int, height: Int) throws {
        var attributes = attributes
        attributes[kCVPixelBufferWidthKey as String] = attributes[kCVPixelBufferWidthKey as String] ?? width
        attributes[kCVPixelBufferHeightKey as String] = attributes[kCVPixelBufferHeightKey as String] ?? height
        attributes[kCVPixelBufferIOSurfacePropertiesKey as String] = [String: Any]()
        CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes as CFDictionary, &pool)
        if pool == nil { throw StageError(key: "Processing failed") }
    }

    func make() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool { CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) }
        guard let buffer else { throw StageError(key: "Processing failed") }
        return buffer
    }
}

/// Converts a frame to the pixel format and size a processor expects, when it differs.
private final class Converter {
    private let session: VTPixelTransferSession
    private let maker: BufferMaker
    private let format: OSType?
    private let width: Int, height: Int

    init(attributes: [String: Any], width: Int, height: Int) throws {
        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: kCFAllocatorDefault, pixelTransferSessionOut: &session)
        guard let session else { throw StageError(key: "Processing failed") }
        self.session = session
        maker = try BufferMaker(attributes: attributes, width: width, height: height)
        let wanted = attributes[kCVPixelBufferPixelFormatTypeKey as String]
        format = (wanted as? NSNumber)?.uint32Value ?? (wanted as? [NSNumber])?.first?.uint32Value
        self.width = width
        self.height = height
    }

    func fit(_ buffer: CVPixelBuffer) throws -> CVPixelBuffer {
        let same = (format == nil || CVPixelBufferGetPixelFormatType(buffer) == format)
            && CVPixelBufferGetWidth(buffer) == width && CVPixelBufferGetHeight(buffer) == height
        if same { return buffer }
        let out = try maker.make()
        guard VTPixelTransferSessionTransferImage(session, from: buffer, to: out) == noErr else {
            throw StageError(key: "Processing failed")
        }
        return out
    }

    deinit { VTPixelTransferSessionInvalidate(session) }
}

private func frame(_ value: TimedBuffer) throws -> VTFrameProcessorFrame {
    guard let made = VTFrameProcessorFrame(buffer: value.buffer, presentationTimeStamp: value.time) else {
        throw StageError(key: "Processing failed")
    }
    return made
}

private func startSession(_ processor: VTFrameProcessor, _ configuration: any VTFrameProcessorConfiguration) throws {
    do {
        try processor.startSession(configuration: configuration)
    } catch {
        throw StageError(key: "This iPhone does not support that processing")
    }
}

/// Temporal noise reduction: each frame is cleaned using its neighbours.
private final class Denoiser {
    private let processor = VTFrameProcessor()
    private let converter: Converter
    private let maker: BufferMaker
    private let strength: Float
    private let ahead: Int, behind: Int
    private var waiting: [TimedBuffer] = []   // frames still to be cleaned, plus look-ahead
    private var history: [TimedBuffer] = []   // already cleaned source frames, most recent last
    private var first = true

    init(width: Int, height: Int, strength: Float) throws {
        guard let configuration = VTTemporalNoiseFilterConfiguration(
            frameWidth: width, frameHeight: height, sourcePixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) else {
            throw StageError(key: "This iPhone does not support that processing")
        }
        try startSession(processor, configuration)
        converter = try Converter(attributes: configuration.sourcePixelBufferAttributes, width: width, height: height)
        maker = try BufferMaker(attributes: configuration.destinationPixelBufferAttributes, width: width, height: height)
        ahead = max(configuration.nextFrameCount ?? 0, 0)
        behind = max(configuration.previousFrameCount ?? 0, 0)
        self.strength = min(max(strength, 0), 1)
    }

    func push(_ input: TimedBuffer) async throws -> [TimedBuffer] {
        waiting.append(TimedBuffer(buffer: try converter.fit(input.buffer), time: input.time))
        guard waiting.count > ahead else { return [] }
        return [try await clean()]
    }

    func finish() async throws -> [TimedBuffer] {
        var out: [TimedBuffer] = []
        while !waiting.isEmpty { out.append(try await clean()) }
        return out
    }

    private func clean() async throws -> TimedBuffer {
        let current = waiting.removeFirst()
        let next = Array(waiting.prefix(ahead))
        let destination = TimedBuffer(buffer: try maker.make(), time: current.time)
        guard let parameters = VTTemporalNoiseFilterParameters(
            sourceFrame: try frame(current), nextFrames: try next.map(frame),
            previousFrames: try history.map(frame), destinationFrame: try frame(destination),
            filterStrength: strength, hasDiscontinuity: first) else { throw StageError(key: "Processing failed") }
        try await perform(processor, parameters)
        first = false
        history.append(current)
        if history.count > behind { history.removeFirst(history.count - behind) }
        return destination
    }

    func end() { processor.endSession() }
}

/// Adds one new frame between each pair, doubling the frame rate.
private final class Interpolator {
    private let processor = VTFrameProcessor()
    private let converter: Converter
    private let maker: BufferMaker
    private var previous: TimedBuffer?

    init(width: Int, height: Int) throws {
        guard let configuration = VTLowLatencyFrameInterpolationConfiguration(
            frameWidth: width, frameHeight: height, numberOfInterpolatedFrames: 1) else {
            throw StageError(key: "This iPhone does not support that processing")
        }
        try startSession(processor, configuration)
        converter = try Converter(attributes: configuration.sourcePixelBufferAttributes, width: width, height: height)
        maker = try BufferMaker(attributes: configuration.destinationPixelBufferAttributes, width: width, height: height)
    }

    func process(_ input: TimedBuffer) async throws -> [TimedBuffer] {
        let current = TimedBuffer(buffer: try converter.fit(input.buffer), time: input.time)
        defer { previous = current }
        guard let previous, CMTimeCompare(current.time, previous.time) > 0 else { return [current] }
        let middle = CMTimeMultiplyByRatio(CMTimeAdd(previous.time, current.time), multiplier: 1, divisor: 2)
        let made = TimedBuffer(buffer: try maker.make(), time: middle)
        guard let parameters = VTLowLatencyFrameInterpolationParameters(
            sourceFrame: try frame(current), previousFrame: try frame(previous),
            interpolationPhase: [0.5], destinationFrames: [try frame(made)]) else {
            throw StageError(key: "Processing failed")
        }
        try await perform(processor, parameters)
        return [made, current]
    }

    func end() { processor.endSession() }
}

/// Doubles the width and height with Apple's super resolution model.
private final class Upscaler {
    private let processor = VTFrameProcessor()
    private let converter: Converter
    private let maker: BufferMaker

    init(width: Int, height: Int) throws {
        let configuration = VTLowLatencySuperResolutionScalerConfiguration(
            frameWidth: width, frameHeight: height, scaleFactor: 2)
        try startSession(processor, configuration)
        converter = try Converter(attributes: configuration.sourcePixelBufferAttributes, width: width, height: height)
        maker = try BufferMaker(attributes: configuration.destinationPixelBufferAttributes,
                                width: width * 2, height: height * 2)
    }

    func process(_ input: TimedBuffer) async throws -> TimedBuffer {
        let source = TimedBuffer(buffer: try converter.fit(input.buffer), time: input.time)
        let made = TimedBuffer(buffer: try maker.make(), time: input.time)
        let parameters = VTLowLatencySuperResolutionScalerParameters(
            sourceFrame: try frame(source), destinationFrame: try frame(made))
        try await perform(processor, parameters)
        return made
    }

    func end() { processor.endSession() }
}
#endif
