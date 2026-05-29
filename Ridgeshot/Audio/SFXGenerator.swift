import AVFoundation
import Accelerate

/// Generates short PCM buffers for one-shot SFX. Synthesized at runtime so the app ships
/// without audio assets.
enum SFXGenerator {

    static func bowstringRelease(sampleRate: Double) -> AVAudioPCMBuffer {
        // Quick "twang" — a damped sine sweep down + a noise burst (string slap).
        let duration: Double = 0.35
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            let envelope = exp(-t * 8)
            let f = 220.0 + 60.0 * exp(-t * 18)
            let sine = sin(2 * .pi * f * t) * envelope * 0.4
            let noise = (Double.random(in: -1...1)) * exp(-t * 35) * 0.25
            return Float(sine + noise)
        }
    }

    static func thwack(intensity: Double, sampleRate: Double) -> AVAudioPCMBuffer {
        // Mid thud body + small click on attack. Intensity 0…1 cleans the sound up.
        let duration: Double = 0.5
        let clean = max(0.3, min(1.0, intensity))
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            let body = sin(2 * .pi * 130 * t) * exp(-t * 6) * 0.5
            let click = (Double.random(in: -1...1)) * exp(-t * 80) * 0.4
            let snap = sin(2 * .pi * 2200 * t) * exp(-t * 50) * 0.15 * clean
            return Float(body + click + snap)
        }
    }

    static func miss(sampleRate: Double) -> AVAudioPCMBuffer {
        // Wooden plonk + low decay
        let duration: Double = 0.6
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            let knock = sin(2 * .pi * 90 * t) * exp(-t * 4) * 0.4
            let bounce = sin(2 * .pi * 180 * (t + 0.04)) * exp(-(t - 0.04) * 8) * (t > 0.04 ? 0.3 : 0)
            let noise = (Double.random(in: -1...1)) * exp(-t * 22) * 0.18
            return Float(knock + bounce + noise)
        }
    }

    // MARK: - Internal

    private static func synthBuffer(sampleRate: Double, duration: Double, generator: (Double) -> Float) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        guard let channels = buffer.floatChannelData else { return buffer }
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let sample = generator(t)
            channels[0][i] = sample
            channels[1][i] = sample
        }
        return buffer
    }
}
