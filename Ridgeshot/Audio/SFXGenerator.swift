import AVFoundation
import Accelerate

/// Generates short PCM buffers for one-shot SFX. Synthesized at runtime so the app ships
/// without audio assets.
///
/// Ridgeshot reskin: the API kept its original method names so callers
/// (GameView, AudioManager) don't change, but the implementations were
/// retuned from the original "bow / arrow / wood-thunk" to "bolt-action rifle / steel-
/// ping / dirt-thud". The musical pad palette in `ProceduralMusicPlayer`
/// shifted alongside this — see that file for the frontier-marksman mood.
enum SFXGenerator {

    /// Rifle shot. Big high-powered cartridge — a .308-class / 6.5 Creedmoor
    /// muzzle blast, not the toy-store BB-gun "pop" the earlier version was
    /// producing. The shot needs to ROLL: instantaneous snap, deep chest
    /// punch, then the report rumbles out across the terrain over ~0.9 s
    /// before it fades. Built from six layers stacked over a longer buffer:
    ///
    ///   1. Click attack (~5 ms) — single noise transient, exp-decayed at
    ///      ~400/s. The muzzle-blast onset.
    ///   2. Crack (~30 ms) — mid-high noise burst (~2-4 kHz), exp-decayed
    ///      at ~70/s, two-stage smoothed. The bullet breaking the sound
    ///      barrier.
    ///   3. Body (~250 ms) — wideband noise shaped at exp(-t * 7) so the
    ///      "boom" lasts a quarter-second instead of decaying inside 100
    ///      ms. Cheap 1-pole low-pass tames the top end so it reads as
    ///      pressure-wave roar, not white noise.
    ///   4. Sub-thump (~350 ms) — 65 Hz → 40 Hz sweep at exp(-t * 4.5).
    ///      The chest punch you feel from a centerfire rifle round.
    ///   5. Mid resonance (~400 ms) — 180 Hz sine with two harmonic
    ///      partials, exp(-t * 5) decay. Gives the report a "throaty"
    ///      character that pure broadband noise lacks.
    ///   6. Rolling tail (180-900 ms) — heavily low-passed noise gated to
    ///      after the body has died, modulated by a slow ~6 Hz tremolo to
    ///      mimic the report bouncing back off ridges and treelines. This
    ///      is the difference between "snap" and "BOOM that rolls".
    static func triggerBreak(sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.90
        // Filter state across samples so the lowpasses have memory.
        var prevBody1: Double = 0
        var prevBody2: Double = 0
        var prevCrack: Double = 0
        var prevCrack2: Double = 0
        var prevTail1: Double = 0
        var prevTail2: Double = 0
        var prevTail3: Double = 0
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            // 1. Click attack — only the first ~5 ms.
            let click = Double.random(in: -1...1) * exp(-t * 400) * 0.55

            // 2. Supersonic crack — mid-band, two-stage smoothed.
            var crack: Double = 0
            if t < 0.04 {
                let rawCrack = Double.random(in: -1...1) * exp(-t * 70)
                prevCrack = prevCrack * 0.3 + rawCrack * 0.7
                prevCrack2 = prevCrack2 * 0.4 + prevCrack * 0.6
                crack = prevCrack2 * 0.50
            }

            // 3. Body — slow-decaying broadband roar. Cascaded 1-pole low-
            // passes keep the timbre dark so the body reads as pressure
            // wave, not hissing noise.
            let rawBody = Double.random(in: -1...1) * exp(-t * 7)
            prevBody1 = prevBody1 * 0.55 + rawBody * 0.45
            prevBody2 = prevBody2 * 0.65 + prevBody1 * 0.35
            let body = prevBody2 * 1.55

            // 4. Sub-thump — chest punch. 65 Hz → 40 Hz over ~80 ms, big
            // amplitude, slow decay. This is what makes the shot READ as a
            // heavy round vs a .22 plinker.
            let subFreq = 65.0 - 25.0 * (1 - exp(-t * 14))
            let sub = sin(2 * .pi * subFreq * t) * exp(-t * 4.5) * 1.10

            // 5. Mid resonance — gives the report a "throat". Fundamental
            // around 180 Hz, plus two harmonics that decay faster so the
            // partial structure thins out as it rings.
            let midF = 180.0
            let mid1 = sin(2 * .pi * midF * t) * exp(-t * 5.0) * 0.55
            let mid2 = sin(2 * .pi * midF * 2.0 * t) * exp(-t * 7.5) * 0.25
            let mid3 = sin(2 * .pi * midF * 3.0 * t) * exp(-t * 11.0) * 0.12
            let mid = mid1 + mid2 + mid3

            // 6. Rolling tail — kicks in after ~180 ms, when the body has
            // died down. Heavily low-passed noise (three cascaded 1-poles)
            // with a slow tremolo so it sounds like the report bouncing
            // off terrain rather than steady hiss.
            var tail: Double = 0
            if t > 0.18 {
                let tt = t - 0.18
                let env = exp(-tt * 3.2) * (1 - exp(-tt * 30))   // attack, then decay
                let rawTail = Double.random(in: -1...1)
                prevTail1 = prevTail1 * 0.93 + rawTail * 0.07
                prevTail2 = prevTail2 * 0.88 + prevTail1 * 0.12
                prevTail3 = prevTail3 * 0.82 + prevTail2 * 0.18
                // 6 Hz tremolo, ~30% modulation depth.
                let tremolo = 0.70 + 0.30 * sin(2 * .pi * 6.0 * tt)
                tail = prevTail3 * env * tremolo * 1.10
            }

            let total = click + crack + body + sub + mid + tail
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
