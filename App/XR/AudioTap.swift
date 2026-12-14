import AVFoundation
import MediaToolbox
import NebulaCore

/// The current sound settings, readable from the audio thread without waiting.
final class SharedAudioSettings: @unchecked Sendable {
    static let shared = SharedAudioSettings()

    private let lock = NSLock()
    private var value = AudioSettings()

    func set(_ new: AudioSettings) {
        lock.lock()
        value = new
        lock.unlock()
    }

    /// Nil when the settings are being changed; the caller keeps the old ones.
    func peek() -> AudioSettings? {
        guard lock.try() else { return nil }
        defer { lock.unlock() }
        return value
    }
}

/// State of one tap. Touched only by that tap's callbacks.
private final class TapState {
    var processor: AudioProcessor?
    var nonInterleaved = false
}

/// Runs the sound effects on a local video's own audio track.
enum AudioTap {
    static func mix(for asset: AVAsset) async -> AVAudioMix? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: nil,
            init: { _, _, storage in
                storage.pointee = Unmanaged.passRetained(TapState()).toOpaque()
            },
            finalize: { tap in
                Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                let state = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let description = format.pointee
                let isFloat = description.mFormatFlags & kAudioFormatFlagIsFloat != 0 && description.mBitsPerChannel == 32
                state.nonInterleaved = description.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
                // Other layouts pass through unchanged.
                state.processor = isFloat && state.nonInterleaved ? AudioProcessor(sampleRate: description.mSampleRate) : nil
            },
            unprepare: { tap in
                let state = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                state.processor = nil
            },
            process: { tap, frames, _, bufferList, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, bufferList, flagsOut, nil, framesOut) == noErr
                else { return }
                let state = Unmanaged<TapState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                guard state.processor != nil else { return }
                if let settings = SharedAudioSettings.shared.peek() { state.processor?.set(settings) }
                let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
                guard let first = buffers.first?.mData else { return }
                let second = buffers.count > 1 ? buffers[1].mData : nil
                state.processor?.process(left: first.assumingMemoryBound(to: Float.self),
                                         right: second?.assumingMemoryBound(to: Float.self),
                                         count: framesOut.pointee)
            })
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks,
                                                kMTAudioProcessingTapCreationFlag_PreEffects, &tap)
        guard status == noErr, let tap else { return nil }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}
