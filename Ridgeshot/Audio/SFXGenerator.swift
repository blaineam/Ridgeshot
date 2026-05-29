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

    /// **Foam-target thud** for 3D animal targets. The old animal
    /// impact reused `thwack`, which mixes a chest-felt sub-thump
    /// (95 Hz sine, 0.40 amp) and a sharp attack click against the
    /// steel-ping ring — together they read as a "fleshy bullet
    /// hitting a body". The user explicitly asked for something
    /// less off-putting.
    ///
    /// Real-world 3D archery / hunting targets are foam blocks with
    /// a shaped outer layer. When struck they produce a soft,
    /// muted shock with very little low-frequency body — nothing
    /// like a chest thump. We rebuild the impact around that
    /// character:
    ///   * a brief mid-band noise SHOCK (low-passed white noise at
    ///     ~1.5 kHz, 30 ms decay) — the surface "give"
    ///   * a damped resonant BODY at ~200 Hz (NOT 95 Hz) which
    ///     decays in ~150 ms — the foam's internal compression
    ///   * a soft DUST puff (filtered noise mid-band) — the
    ///     particulate the impact kicks loose
    /// No deep sub-thump, no sharp click. `intensity` is 0…1
    /// (score / 11): higher scores read with a slightly louder body.
    static func foamThud(intensity: Double, sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.40
        let clean = max(0.3, min(1.0, intensity))
        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            // Mid-band SHOCK — surface impact. Decays in ~30 ms.
            let shockEnv = exp(-t * 90)
            let shock = Double.random(in: -1...1) * shockEnv * 0.30 * clean
            // BODY — damped resonance, the foam compressing. 200 Hz
            // is the sweet spot between "felt" and "fleshy"; lower
            // would read as chest, higher as click.
            let bodyDecay = 17.0 - 5.0 * clean // 12–17, harder hits ring longer
            let body = sin(2 * .pi * 200 * t) * exp(-t * bodyDecay) * 0.28 * clean
            // Soft DUST puff — mid-band noise with a gentle attack
            // (not an instant transient like a click).
            let dustAttack = 1 - exp(-t * 28)
            let dustDecay = exp(-t * 6)
            let dust = Double.random(in: -1...1) * dustAttack * dustDecay * 0.13 * clean
            let total = shock + body + dust
            return Float(max(-1, min(1, total)))
        }
    }

    /// Glass shatter — broadband noise only, no sine partials.
    ///
    /// User feedback: "the bottle break sound is too digital sounding I want
    /// it to sound like actual glass breaking not the digital sounding
    /// effect you generated." The prior version mixed sine oscillators into
    /// the shard cascade + tinkle layer at random pitches, which produced a
    /// recognisably synthetic edge — even though each shard was brief, the
    /// ear picks up pitched sine content as "machine, not glass."
    ///
    /// This rewrite drops every sine oscillator. Each layer is shaped
    /// white noise put through a single-sample state-variable bandpass
    /// filter (running across the buffer's samples — no per-sample
    /// `pow`/`sin` calls) whose centre frequency is randomised per shard
    /// event. Real glass at high speed reads as noise with high-mid
    /// emphasis, not as pitched tones; matching the physics gets you 80 %
    /// of the way to "real."
    ///
    /// Layers:
    ///   1. Initial crash (0-30 ms) — broadband noise → cascaded one-pole
    ///      high-passes → spectrum centred at ~2-8 kHz. Sharp attack,
    ///      ~25 ms decay.
    ///   2. Body collapse (10-180 ms) — mid-band noise through a moving
    ///      bandpass filter whose centre wanders 1.2-3.5 kHz, simulating
    ///      multiple plates flexing as the bottle structure fails.
    ///   3. Shard cascade (20-450 ms) — many short noise pulses, each
    ///      bandpassed at a randomly-picked centre frequency between 2
    ///      and 8 kHz. Spawn cadence is random (Poisson-ish), energy
    ///      sparsens over the tail. NO sine — just filtered noise.
    ///   4. Tinkle tail (100-600 ms) — sparse very-high-frequency noise
    ///      bursts (5-11 kHz), narrower bandpass so each reads as a
    ///      distinct glassy "clink" without any tonal centre.
    ///   5. Low-pass thud (0-80 ms) — broadband noise through a hard
    ///      low-pass at ~140 Hz so the impact feels grounded by mass.
    ///      Sub-bass thud, not a sine, so no whistle.
    static func glassBreak(sampleRate: Double) -> AVAudioPCMBuffer {
        let duration: Double = 0.65

        // High-pass filter state for the initial crash (cascaded one-poles).
        var hp1Prev: Double = 0
        var hp1PrevIn: Double = 0
        var hp2Prev: Double = 0
        var hp2PrevIn: Double = 0

        // State-variable bandpass for the body-collapse layer (moving Fc).
        var svfBp1Y: Double = 0
        var svfBp1Y2: Double = 0
        var bodyFc: Double = 2_400.0
        var bodyFcTarget: Double = 2_400.0
        var nextBodyFcChangeAt: Double = 0.015

        // Cascade scheduler (broadband shards). Each shard has its own
        // bandpass state so we can change Fc without zipper noise.
        var nextShardAt = 0.012
        var shardEnergy = 1.0
        var shardFc: Double = 4_000.0
        var shardBp1Y: Double = 0
        var shardBp1Y2: Double = 0

        // Tinkle scheduler (high, narrow shards rolling on the floor).
        var nextTinkleAt = 0.08
        var tinkleEnergy = 0.6
        var tinkleFc: Double = 7_500.0
        var tinkleBp1Y: Double = 0
        var tinkleBp1Y2: Double = 0

        // Low-pass state for the sub thud.
        var lp1Prev: Double = 0
        var lp2Prev: Double = 0

        return synthBuffer(sampleRate: sampleRate, duration: duration) { t in
            // ── 1. Initial crash — high-passed broadband noise ──
            // y = a·(y_prev + x − x_prev), 12 dB/oct slope from two cascades.
            let rawCrash = Double.random(in: -1...1) * exp(-t * 42) * (1 - exp(-t * 900))
            let a1 = 0.88
            let hp1 = a1 * (hp1Prev + rawCrash - hp1PrevIn)
            hp1Prev = hp1; hp1PrevIn = rawCrash
            let a2 = 0.88
            let hp2 = a2 * (hp2Prev + hp1 - hp2PrevIn)
            hp2Prev = hp2; hp2PrevIn = hp1
            let crash = hp2 * 0.80

            // ── 2. Body collapse — mid-band noise through a wandering BP ──
            // Centre frequency drifts every 25-40 ms to simulate different
            // plate sections snapping. SVF approximation: cascade two
            // 1-pole all-passes around the centre frequency.
            if t >= nextBodyFcChangeAt {
                bodyFcTarget = Double.random(in: 1_200...3_500)
                nextBodyFcChangeAt = t + 0.025 + Double.random(in: 0...0.015)
            }
            bodyFc += (bodyFcTarget - bodyFc) * 0.05
            let bodyRaw = Double.random(in: -1...1) * exp(-t * 14) * (1 - exp(-t * 220))
            let bodyDt = 1.0 / sampleRate
            let bodyW = 2 * .pi * bodyFc * bodyDt
            // 1-pole BP approximation: high-pass minus low-pass output
            svfBp1Y = svfBp1Y + bodyW * (bodyRaw - svfBp1Y - svfBp1Y2)
            svfBp1Y2 = svfBp1Y2 + bodyW * svfBp1Y
            let body = svfBp1Y * 0.55

            // ── 3. Shard cascade ──
            // Schedule a new shard event with randomised centre frequency.
            if t >= nextShardAt {
                shardFc = Double.random(in: 2_000...8_000)
                shardEnergy *= 0.93
                let spacing = 0.014 + Double.random(in: 0...0.032)
                nextShardAt = t + spacing
            }
            let shardLocalT = max(0, t - (nextShardAt - 0.014))
            if shardLocalT < 0.014 {
                let shardRaw = Double.random(in: -1...1)
                let shardW = 2 * .pi * shardFc / sampleRate
                shardBp1Y = shardBp1Y + shardW * (shardRaw - shardBp1Y - shardBp1Y2)
                shardBp1Y2 = shardBp1Y2 + shardW * shardBp1Y
                let env = exp(-shardLocalT * 280) * (1 - exp(-shardLocalT * 1_600))
                let cascade = shardBp1Y * env * shardEnergy * 0.65
                let _ = cascade  // accumulated below
                _ = cascade
            }
            // (Re-read inside the accumulation expression so we don't
            // accidentally compose-on-stale state.)
            let cascadeOut: Double = {
                guard shardLocalT >= 0, shardLocalT < 0.014 else { return 0 }
                let env = exp(-shardLocalT * 280) * (1 - exp(-shardLocalT * 1_600))
                return shardBp1Y * env * shardEnergy * 0.65
            }()

            // ── 4. Tinkle tail — narrow high BP noise pulses ──
            if t >= nextTinkleAt {
                tinkleFc = Double.random(in: 5_000...11_000)
                tinkleEnergy *= 0.86
                let spacing = 0.05 + Double.random(in: 0...0.10)
                nextTinkleAt = t + spacing
            }
            let tinkleLocalT = max(0, t - (nextTinkleAt - 0.05))
            var tinkle: Double = 0
            if tinkleLocalT < 0.05 {
                let tinkleRaw = Double.random(in: -1...1)
                let tinkleW = 2 * .pi * tinkleFc / sampleRate
                tinkleBp1Y = tinkleBp1Y + tinkleW * (tinkleRaw - tinkleBp1Y - tinkleBp1Y2)
                tinkleBp1Y2 = tinkleBp1Y2 + tinkleW * tinkleBp1Y
                let env = exp(-tinkleLocalT * 95) * (1 - exp(-tinkleLocalT * 700))
                tinkle = tinkleBp1Y * env * tinkleEnergy * 0.45
            }

            // ── 5. Low-passed thud (broadband noise → ~140 Hz LP) ──
            // No sine — keeps the impact mass cue tonally neutral.
            let thudRaw = Double.random(in: -1...1) * exp(-t * 30)
            lp1Prev = lp1Prev * 0.95 + thudRaw * 0.05
            lp2Prev = lp2Prev * 0.95 + lp1Prev * 0.05
            let thud = lp2Prev * 4.8 * 0.35

            let total = crash + body + cascadeOut + tinkle + thud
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
