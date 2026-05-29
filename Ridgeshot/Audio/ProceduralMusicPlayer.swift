import AVFoundation
import Foundation

/// Frontier marksman music bed: deep brass-pad fundamentals + sustained
/// strings, occasional low percussive wood (tom-like), a distant prairie
/// wind layer, and the rare bird call. Patient, deliberate, sparse.
///
/// Originally an E-minor pentatonic pluck loop tuned for an marksman game.
/// Retuned for Ridgeshot: lower key (D minor), slower note rate, brass
/// formants on the pad, low tom hits on irregular boundaries, a pink-ish
/// noise wind layer with slow LFO envelopes, and a sparse glissando bird
/// call. Loop length kept at 24 s so the background-synth scheduling
/// budget that the previous comment block describes is unchanged.
final class ProceduralMusicPlayer {

    private let player = AVAudioPlayerNode()
    private let mixer: AVAudioMixerNode
    private let engine: AVAudioEngine
    private var started = false
    /// Format the player was CONNECTED with at init. Buffers must be
    /// generated at this exact format or `scheduleBuffer` throws an
    /// NSException — the engine's live `outputFormat` can drift after
    /// audio-route changes (headphones, simulator, AirPlay) while the
    /// connection format stays fixed until the graph is rebuilt.
    /// Caching here was the same fix AudioManager already had for SFX.
    private let connectionFormat: AVAudioFormat

    init(engine: AVAudioEngine, mixer: AVAudioMixerNode) {
        self.engine = engine
        self.mixer = mixer
        engine.attach(player)
        let format = engine.outputNode.outputFormat(forBus: 0)
        self.connectionFormat = format
        engine.connect(player, to: mixer, format: format)
        // Pad sits a touch louder than the previous pluck mix — the brass
        // formants are darker so they need a little more headroom to read
        // over typical phone speakers.
        player.volume = 0.22
    }

    func start() {
        guard !started else { return }
        started = true
        // Start the player immediately (silent) and generate the first buffer
        // off-main. Without this, the main thread blocks for ~half a second
        // synthesising 24s of audio at app launch — which audibly stutters all
        // other audio, including launch sounds and SFX.
        player.play()
        scheduleNextLoop()
    }

    func stop() {
        started = false
        player.stop()
    }

    private func scheduleNextLoop() {
        // Always synth at the CONNECTION format — never re-read the
        // engine's live output format here. See `connectionFormat` for
        // why this was crashing in simulator after a route change.
        let format = connectionFormat
        // Synthesise on a background queue (.utility — low priority, doesn't
        // compete with audio thread). When done, hop back to main and schedule.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let buffer = Self.generateLoop(format: format, durationSeconds: 24)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.started else { return }
                // Belt-and-braces: if the buffer's format somehow doesn't
                // match the player's connection format, skip this loop
                // rather than throwing. The engine config change handler
                // will rebuild on the next route event.
                guard buffer.format.sampleRate == format.sampleRate,
                      buffer.format.channelCount == format.channelCount else {
                    return
                }
                self.player.scheduleBuffer(buffer, at: nil, options: []) { [weak self] in
                    DispatchQueue.main.async {
                        guard let self, self.started else { return }
                        self.scheduleNextLoop()
                    }
                }
            }
        }
    }

    private static func generateLoop(format: AVAudioFormat, durationSeconds: Double) -> AVAudioPCMBuffer {
        let sampleRate = format.sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * durationSeconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount

        // Frontier marksman tonality: D minor, low and patient.
        // D2 = 73.42, A2 = 110.00, F2 = 87.31, C3 = 130.81
        // String voices stay in the mid register; tom hits use the low D.
        // Sparse pentatonic for the optional sustained-string note line.
        // D minor pentatonic: D F G A C → D3 F3 G3 A3 C4
        let stringScale: [Double] = [146.83, 174.61, 196.00, 220.00, 261.63]

        // Slower note rate — bow loop was 0.9…2.2 s between events; this
        // is 3.5…6.5 s, more in the spirit of a film-score motif than a
        // melody. Long sustains.
        var notes: [(start: Double, freq: Double, dur: Double)] = []
        var t: Double = 0
        var rng = SystemRandomNumberGenerator()
        while t < durationSeconds {
            let freq = stringScale.randomElement(using: &rng) ?? 220
            let dur = Double.random(in: 3.0...5.5, using: &rng)
            notes.append((start: t, freq: freq, dur: dur))
            t += Double.random(in: 3.5...6.5, using: &rng)
        }

        // Wood tom hits on irregular boundaries. Low-frequency, short
        // decay, very dry. 3-5 hits across the 24s loop.
        var toms: [Double] = []
        var tt: Double = Double.random(in: 1.0...3.0, using: &rng)
        while tt < durationSeconds - 1 {
            toms.append(tt)
            tt += Double.random(in: 4.5...7.5, using: &rng)
        }

        // Bird call(s) — rare, far away. Each is a short downward-glide
        // sine ~120 ms. 1-2 across the loop, sometimes none.
        var birds: [Double] = []
        let birdCount = Int.random(in: 0...2, using: &rng)
        for _ in 0..<birdCount {
            birds.append(Double.random(in: 2.0...(durationSeconds - 2.0), using: &rng))
        }

        guard let channels = buffer.floatChannelData else { return buffer }

        // Filter state for the wind layer — running low-pass over the
        // pink-ish noise so it doesn't sound like a hiss.
        var windLP1: Double = 0
        var windLP2: Double = 0

        for i in 0..<Int(frameCount) {
            let time = Double(i) / sampleRate
            var sample: Double = 0

            // --- Brass pad (deep, sustained) ---
            // Two layered low sines on D + A (root + fifth) with a slow
            // amplitude LFO gives the "breath" of the brass section. A
            // tiny upper-octave shimmer adds the formant character.
            let padFreqRoot: Double = 73.42  // D2
            let padFreqFifth: Double = 110.0 // A2
            let padFreqOctaveRoot: Double = 146.83 // D3 — formant
            let breathLFO = 0.55 + 0.45 * sin(2 * .pi * 0.05 * time)
            let breathLFO2 = 0.55 + 0.45 * sin(2 * .pi * 0.037 * (time + 7))
            sample += sin(2 * .pi * padFreqRoot * time) * 0.085 * breathLFO
            sample += sin(2 * .pi * padFreqFifth * time) * 0.060 * breathLFO2
            // Brass formant (low-passed-feeling — generated by adding a
            // very slight third harmonic at low gain so the timbre isn't
            // a pure sine).
            sample += sin(2 * .pi * padFreqRoot * 3 * time) * 0.012 * breathLFO
            sample += sin(2 * .pi * padFreqOctaveRoot * time) * 0.025 * breathLFO

            // --- Sustained string notes (sparse, long-bowed) ---
            for note in notes {
                let nt = time - note.start
                if nt < 0 || nt > note.dur { continue }
                // Slow attack (~0.6 s) + slow decay — bowed-string envelope.
                let attack = 1 - exp(-nt * 1.6)
                let release = exp(-nt / max(0.2, note.dur * 0.7))
                let env = attack * release
                // Slight vibrato — a sustained string voice without
                // any modulation reads as a synth sine; this 5 Hz wobble
                // makes it feel "played".
                let vib = 1 + 0.004 * sin(2 * .pi * 5.5 * nt)
                let f = note.freq * vib
                sample += sin(2 * .pi * f * nt) * env * 0.10
                // Second harmonic for body.
                sample += sin(2 * .pi * f * 2 * nt) * env * 0.025
            }

            // --- Low tom hits ---
            // Each hit is a fast sine sweep from ~120 Hz → ~60 Hz with
            // a sharp attack and ~250 ms decay. Tiny noise transient on
            // the attack for the stick-on-skin sound.
            for tom in toms {
                let dt = time - tom
                if dt < 0 || dt > 0.35 { continue }
                let pitchEnv = exp(-dt * 14)
                let f = 60.0 + 60.0 * pitchEnv
                let amp = exp(-dt * 6.0) * 0.30
                sample += sin(2 * .pi * f * dt) * amp
                if dt < 0.015 {
                    sample += Double.random(in: -1...1) * (1 - dt / 0.015) * 0.08
                }
            }

            // --- Prairie wind (pink-ish noise, very low level) ---
            // White noise → two cascaded one-pole low-passes → slow LFO
            // amplitude. A long, ~14 s sinusoid + a faster ~3 s sinusoid
            // produce the "gusts" without sounding mechanically periodic.
            let rawNoise = Double.random(in: -1...1)
            windLP1 = windLP1 * 0.93 + rawNoise * 0.07
            windLP2 = windLP2 * 0.85 + windLP1 * 0.15
            let gust = 0.5 + 0.5 * sin(2 * .pi * (1.0 / 14.0) * time)
            let flutter = 0.7 + 0.3 * sin(2 * .pi * (1.0 / 3.3) * (time + 1.7))
            sample += windLP2 * 0.085 * gust * flutter

            // --- Bird call (rare, very high, short downward glide) ---
            for bird in birds {
                let bt = time - bird
                if bt < 0 || bt > 0.18 { continue }
                let glide = 2400.0 - 800.0 * (bt / 0.18)
                let env = exp(-bt * 25) * (1 - exp(-bt * 200))
                sample += sin(2 * .pi * glide * bt) * env * 0.04
            }

            // Smooth fade in/out across the loop boundary to avoid clicks.
            let edgeFade = min(1, time / 1.5) * min(1, (durationSeconds - time) / 1.5)
            sample *= edgeFade

            let s = Float(max(-1, min(1, sample)))
            channels[0][i] = s
            channels[1][i] = s
        }
        return buffer
    }
}
