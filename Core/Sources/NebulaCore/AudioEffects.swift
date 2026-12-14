import Foundation

/// Sound settings for local video.
public struct AudioSettings: Codable, Equatable, Sendable {
    public var dialogue: Float = 0   // 0...1 lifts voices
    public var width: Float = 1      // 0 mono, 1 as recorded, 2 widest
    public var night: Float = 0      // 0...1 reduces the gap between quiet and loud
    public var bass: Float = 0       // decibels, -12...12
    public var treble: Float = 0     // decibels, -12...12

    public init() {}

    public var isNeutral: Bool { self == AudioSettings() }
}

/// Second-order filter, after the Audio EQ Cookbook by Robert Bristow-Johnson.
struct Biquad {
    private var b0: Float = 1, b1: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    private var z1: Float = 0, z2: Float = 0

    enum Kind { case lowShelf, highShelf, peak }

    mutating func configure(_ kind: Kind, frequency: Double, gain: Float, sampleRate: Double, q: Double = 0.707) {
        let a = pow(10, Double(gain) / 40)
        let w = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
        let c = cos(w), alpha = sin(w) / (2 * q), root = 2 * a.squareRoot() * alpha
        let n: (Double, Double, Double), d: (Double, Double, Double)
        switch kind {
        case .peak:
            n = (1 + alpha * a, -2 * c, 1 - alpha * a)
            d = (1 + alpha / a, -2 * c, 1 - alpha / a)
        case .lowShelf:
            n = (a * ((a + 1) - (a - 1) * c + root), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - root))
            d = ((a + 1) + (a - 1) * c + root, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - root)
        case .highShelf:
            n = (a * ((a + 1) + (a - 1) * c + root), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - root))
            d = ((a + 1) - (a - 1) * c + root, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - root)
        }
        b0 = Float(n.0 / d.0)
        b1 = Float(n.1 / d.0)
        b2 = Float(n.2 / d.0)
        a1 = Float(d.1 / d.0)
        a2 = Float(d.2 / d.0)
    }

    @inline(__always)
    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

/// Processes stereo audio in place. Not thread safe: one instance per audio tap.
public struct AudioProcessor {
    private var sampleRate: Double
    private var settings = AudioSettings()
    private var bass = (Biquad(), Biquad())
    private var treble = (Biquad(), Biquad())
    private var voice = Biquad()
    private var envelope: Float = 0
    private let attack: Float
    private let release: Float

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate > 0 ? sampleRate : 48_000
        attack = Float(exp(-1 / (0.005 * self.sampleRate)))
        release = Float(exp(-1 / (0.25 * self.sampleRate)))
        set(AudioSettings(), force: true)
    }

    public mutating func set(_ new: AudioSettings, force: Bool = false) {
        guard force || new != settings else { return }
        settings = new
        bass.0.configure(.lowShelf, frequency: 150, gain: new.bass, sampleRate: sampleRate)
        bass.1.configure(.lowShelf, frequency: 150, gain: new.bass, sampleRate: sampleRate)
        treble.0.configure(.highShelf, frequency: 5_000, gain: new.treble, sampleRate: sampleRate)
        treble.1.configure(.highShelf, frequency: 5_000, gain: new.treble, sampleRate: sampleRate)
        voice.configure(.peak, frequency: 2_200, gain: new.dialogue * 9, sampleRate: sampleRate, q: 0.8)
    }

    /// `right` may be nil for a mono track.
    public mutating func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>?, count: Int) {
        guard !settings.isNeutral else { return }
        let night = min(max(settings.night, 0), 1)
        for i in 0..<count {
            var l = left[i]
            var r = right?[i] ?? l
            // Voices usually sit in the middle of the mix.
            var mid = (l + r) * 0.5
            var side = (l - r) * 0.5 * min(max(settings.width, 0), 2)
            mid = voice.process(mid)
            side *= 1 - settings.dialogue * 0.3
            l = bass.0.process(mid + side)
            r = bass.1.process(mid - side)
            l = treble.0.process(l)
            r = treble.1.process(r)

            if night > 0 {
                let peak = max(abs(l), abs(r))
                envelope = peak + (envelope - peak) * (peak > envelope ? attack : release)
                // 4:1 above -24 dB, with make-up gain so quiet speech gets louder.
                let threshold: Float = 0.063
                let over = envelope > threshold ? pow(threshold / envelope, 0.75 * night) : 1
                let gain = over * (1 + night * 1.2)
                l *= gain
                r *= gain
            }
            left[i] = Self.limit(l)
            right?[i] = Self.limit(r)
        }
    }

    /// Leaves normal levels alone and rounds off anything that would clip.
    private static func limit(_ x: Float) -> Float {
        let knee: Float = 0.9
        let level = abs(x)
        guard level > knee else { return x }
        let rounded = knee + (1 - knee) * tanh((level - knee) / (1 - knee))
        return x < 0 ? -rounded : rounded
    }
}
