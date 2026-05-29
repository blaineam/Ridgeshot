import AVFoundation
import Accelerate

/// Generates short PCM buffers for one-shot SFX. Synthesized at runtime so the app ships
/// without audio assets.
///
/// Ridgeshot reskin: the API kept its original method names so callers
/// (GameView, AudioManager) don't change, but the implementations were
/// retuned from "bow / arrow / wood-thunk" to "bolt-action rifle / steel-
/// ping / dirt-thud". The musical pad palette in `ProceduralMusicPlayer`
/// shifted alongside this — see that file for the frontier-marksman mood.
enum SFXGenerator {

    /// Rifle shot release. Sharp pressure-wave transient (~120 ms) with an
    /// optional supersonic snap layered into the first ~50 ms — the bullet
    /// breaking the sound barrier. Total buffer is ~300 ms so the tail of
    /// the muzzle report can ring out + fade.
    ///
    /// Layers:
    ///   1. Click attack — a single-sample-wide noise burst, exp-decayed at
    ///      ~400/s. This is the muzzle blast's onset transient.
    ///   2. Body — wideband noise shaped by a fast exp(-t*22) envelope. A
    ///      shallow low-pass via a 2-sample running average gives it the
    ///      "boomy" cracked-air quality without sounding like a fart.
    ///   3. Sub-thump — a low sine around 70 Hz dropping toward 45 Hz,
    ///      env exp(-t*10). The chest-thump component.
    ///   4. Supersonic crack — a higher noise burst (env exp(-t*60))
    ///      windowed to the first 50 ms only, weighted toward 2-4 kHz by
    ///      tiny biquad-style smoothing. This is what people perceive as
    ///      the "snap" of the round breaking the sound barrier.
    static func bowstringRelease(sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.30
        // Pre-compute one running noise state so the lowpass on the body
        // has memory between samples.
        var prevBody: Double = 0
        var prevCrack: Double = 0
        var prevCrack2: Double = 0
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            // Click attack — only the first ~5 ms.
            let click = (Double.random(in: -1...1)) * exp(-t * 400) * 0.5
            // Body: shaped wideband noise → cheap 1-pole low-pass to
            // remove the thin/zippy quality. Heavy attack, ~120 ms decay.
            let rawBody = Double.random(in: -1...1) * exp(-t * 22)
            prevBody = prevBody * 0.55 + rawBody * 0.45
            let body = prevBody * 0.85
            // Sub-thump: 70→45 Hz drop with ~100 ms decay. The bass.
            let subFreq = 70.0 - 25.0 * (1 - exp(-t * 18))
            let sub = sin(2 * .pi * subFreq * t) * exp(-t * 10) * 0.55
            // Supersonic crack — only present for the first 50 ms.
            var crack: Double = 0
            if t < 0.05 {
                let rawCrack = Double.random(in: -1...1) * exp(-t * 60)
                // Two-stage smoothing → keeps mids/highs, kills the very
                // top end so it doesn't sound like white noise.
                prevCrack = prevCrack * 0.3 + rawCrack * 0.7
                prevCrack2 = prevCrack2 * 0.4 + prevCrack * 0.6
                crack = prevCrack2 * 0.42
            }
            let total = click + body + sub + crack
            return Float(max(-1, min(1, total)))
        }
    }

    /// Bolt cycle — 4-step mechanical click-click ~400 ms total: bolt lift
    /// (~0 ms), bolt pull-back (~110 ms), bolt push-forward (~240 ms),
    /// bolt lock-down (~340 ms). Each "click" is a short metallic noise
    /// burst with a small ringing sine component for the brass/steel
    /// resonance. Currently unused by GameView but exposed for the next
    /// pass.
    static func boltCycle(sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.45
        let steps: [(at: Double, freq: Double, amp: Double, decay: Double)] = [
            // lift — quick, bright
            (0.000, 1800, 0.55, 90),
            // pull-back — duller, more metal
            (0.110, 1200, 0.50, 70),
            // push-forward — duller still
            (0.240, 1100, 0.50, 70),
            // lock-down — heaviest, lowest, longest ring
            (0.340, 900,  0.65, 55),
        ]
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            var sample: Double = 0
            for step in steps {
                let st = t - step.at
                if st < 0 || st > 0.12 { continue }
                // Click body: brief noise burst.
                let noise = Double.random(in: -1...1) * exp(-st * step.decay) * 0.55
                // Metallic ring: sine at the step's freq.
                let ring = sin(2 * .pi * step.freq * st) * exp(-st * (step.decay * 0.7)) * 0.35
                sample += (noise + ring) * step.amp
            }
            return Float(max(-1, min(1, sample)))
        }
    }

    /// Brass eject — small metallic "ting" (~150 ms). A short high-pitched
    /// sine with a noise transient + a second partial for the brass
    /// shimmer. Plays after a shot.
    static func brassEject(sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.18
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            // Tiny tick onset.
            let tick = Double.random(in: -1...1) * exp(-t * 220) * 0.35
            // Fundamental ring around 2.6 kHz.
            let f1 = 2600.0
            let r1 = sin(2 * .pi * f1 * t) * exp(-t * 14) * 0.28
            // Second partial — gives it the "brass" timbre vs a pure tone.
            let f2 = 3850.0
            let r2 = sin(2 * .pi * f2 * t) * exp(-t * 22) * 0.18
            // Slight inharmonic shimmer.
            let f3 = 5200.0
            let r3 = sin(2 * .pi * f3 * t) * exp(-t * 30) * 0.10
            return Float(tick + r1 + r2 + r3)
        }
    }

    /// Hit confirmation tone for a successful shot. Originally a wooden
    /// "thwack" — retuned as a steel-target ping with a short sub-thump
    /// underneath. `intensity` is 0…1, mapped from score / 11. Higher
    /// scores produce a brighter, longer ring.
    static func thwack(intensity: Double, sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.55
        let clean = max(0.3, min(1.0, intensity))
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            // Steel ping: bright fundamental + slightly inharmonic partial.
            // Higher intensity → slower decay = clearer, longer ring.
            let ringDecay = 9.0 - 3.5 * clean // 9.0 down to 5.5
            let f1 = 1100.0 + 200.0 * clean
            let ping1 = sin(2 * .pi * f1 * t) * exp(-t * ringDecay) * 0.42 * clean
            let f2 = f1 * 2.76 // inharmonic — steel, not a clean tone
            let ping2 = sin(2 * .pi * f2 * t) * exp(-t * (ringDecay * 1.6)) * 0.18 * clean
            // Attack click — the impact transient.
            let click = Double.random(in: -1...1) * exp(-t * 180) * 0.5
            // Sub thump: chest-felt low.
            let thump = sin(2 * .pi * 95 * t) * exp(-t * 12) * 0.40
            // Tiny dirt/dust noise tail.
            let dust = Double.random(in: -1...1) * exp(-t * 35) * 0.10
            let total = ping1 + ping2 + click + thump + dust
            return Float(max(-1, min(1, total)))
        }
    }

    /// Glass-shatter hit. Procedurally layered:
    ///   * sharp noise transient (the impact)
    ///   * three high-frequency inharmonic partials decaying fast (the
    ///     ring of the shards leaving)
    ///   * cascading short noise bursts thinning over the tail (the
    ///     shards bouncing on the rail before they fall)
    ///   * faint low rumble (rail vibration)
    static func glassBreak(sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.75
        // Pre-seed a deterministic-ish per-instance shard timing so the
        // cascade doesn't sound looped if multiple bottles break together.
        var nextShard = 0.025
        var shardEnergy = 1.0
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            // 1. Sharp impact transient — wide-band noise, ~5ms decay.
            let impact = Double.random(in: -1...1) * exp(-t * 320) * 0.55
            // 2. Three high-freq inharmonic partials (the brittle ring).
            //    Mid-2k to 6k, decaying fast.
            let r1 = sin(2 * .pi * 2400 * t) * exp(-t * 22) * 0.20
            let r2 = sin(2 * .pi * 4100 * t) * exp(-t * 28) * 0.16
            let r3 = sin(2 * .pi * 5700 * t) * exp(-t * 34) * 0.12
            // 3. Cascading shards — random short noise bursts whose
            //    spacing grows and energy shrinks across the tail.
            var cascade: Double = 0
            if t >= nextShard {
                cascade = Double.random(in: -1...1) * shardEnergy * 0.35
                // Increase spacing, decrease energy
                let spacing = 0.025 + Double.random(in: 0...0.045)
                nextShard = t + spacing
                shardEnergy *= 0.92
            }
            // 4. Faint low rail-rumble.
            let rumble = sin(2 * .pi * 80 * t) * exp(-t * 6) * 0.18
            let total = impact + r1 + r2 + r3 + cascade + rumble
            return Float(max(-1, min(1, total)))
        }
    }

    /// Hit confirmation tone for a miss. Originally a wooden plonk —
    /// retuned as a dirt thud: low broadband whump, no ring.
    static func miss(sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.55
        var prevDirt: Double = 0
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            // Soft low sine — the "whump".
            let lowThud = sin(2 * .pi * 75 * t) * exp(-t * 7) * 0.42
            // Filtered noise dirt cloud — broadband with a 1-pole low-pass
            // so it doesn't sound zippy.
            let rawDirt = Double.random(in: -1...1) * exp(-t * 14)
            prevDirt = prevDirt * 0.7 + rawDirt * 0.3
            let dirt = prevDirt * 0.65
            // Faint mid pebble click — a few small scatters in the first 60ms.
            let pebble: Double = (t < 0.06 && Double.random(in: 0...1) > 0.97)
                ? Double.random(in: -1...1) * 0.18
                : 0
            return Float(lowThud + dirt + pebble)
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
