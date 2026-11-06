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

    /// nil when the output node reports no usable format (no output
    /// hardware right now) — connecting with it would abort the app. See
    /// `AVAudioFormat.isUsableForConnection`.
    init?(engine: AVAudioEngine, mixer: AVAudioMixerNode) {
        let format = engine.outputNode.outputFormat(forBus: 0)
        guard format.isUsableForConnection else { return nil }
        self.engine = engine
        self.mixer = mixer
        self.connectionFormat = format
        engine.attach(player)
        engine.connect(player, to: mixer, format: format)
        // Pad sits a touch louder than the previous pluck mix — the brass
        // formants are darker so they need a little more headroom to read
        // over typical phone speakers.
        player.volume = 0.22
    }

    func start() {
        guard !started else { return }
        started = true
        // Schedule the first buffer BEFORE play(). The earlier shape (play()
        // first, schedule async) raised an NSException from
        // AVAudioPlayerNodeImpl::StartImpl when start() was called after the
        // session had been quietly suspended between routes — engine.isRunning
        // still reported true but the underlying audio unit wasn't playable
        // and play() on an empty node tipped it into a hard exception.
        // Queueing a buffer first puts the node in a known-playable state
        // before play() fires.
        scheduleNextLoop(playOnSchedule: true)
    }

    func stop() {
        started = false
        player.stop()
    }

    private func scheduleNextLoop(playOnSchedule: Bool = false) {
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
                // Only call play() after a buffer has been queued — and only
                // when the engine is genuinely running. Both guards together
                // prevent the StartImpl NSException.
                if playOnSchedule, self.engine.isRunning, !self.player.isPlaying {
                    self.player.play()
                }
            }
        }
    }

    private static func generateLoop(format: AVAudioFormat, durationSeconds: Double) -> AVAudioPCMBuffer {
        let sampleRate = format.sampleRate
        let frameCount = AVAudioFrameCount(sampleRate * durationSeconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount

        // ── Why this is so spare now ─────────────────────────────────
        // The two prior passes layered enough modulation on top of pure
        // sine partials that the loop read as an alien spaceship: a
        // ~0.04 Hz "breathing" LFO swung the pad amplitude, the pad
        // stacked 3rd harmonics of root AND fifth (220.26 vs 220.00 Hz
        // → a 0.26 Hz beat = a wawawawa every 4 seconds), and the
        // string notes had 5 Hz sine vibrato. All three are classic
        // "vintage synth lead" tells. None of them belong in a film-
        // score-style frontier marksman bed.
        //
        // Strategy now:
        //   1. Lock the pad to a single harmonic series of D2 — root +
        //      octave + perfect twelfth — so every partial is an exact
        //      integer multiple of one fundamental. Zero beating.
        //   2. NO amplitude LFOs anywhere. The pad sits at a constant
        //      level; dynamics come from the overlapping note envelopes
        //      and the wind layer only.
        //   3. NO vibrato on notes. Pure long sustained drones with a
        //      slow attack/release. A real cinematic pedal does not
        //      wobble — wobble = synth.
        //   4. Drop the wind flutter LFO. Keep a single very slow gust
        //      so the wind level still varies but at ~14 s per cycle,
        //      below the threshold of "wavery".
        //
        // Result: a patient harmonic drone with sparse note motion.
        // Closer to Brian Eno / Ry Cooder pedal-tone work; nothing in
        // the spectrum to read as a UFO.
        // ─────────────────────────────────────────────────────────────

        // Note scale: keep notes that are JUST-INTONATION harmonics of
        // the D2 root so they don't beat against the pad. The choices:
        //   D3 = 2×D2  = 146.83 (octave)
        //   A3 = 3×D2  = 220.26 (perfect twelfth — fifth + octave)
        //   D4 = 4×D2  = 293.66 (two octaves)
        //   F4 ≈ 5×D2  = 367.10 (just-major-third above D4 ≈ F#-flat —
        //                        the spectral series. Reads as a soft
        //                        modal colour, neither major nor minor.)
        // F4 from the 5th harmonic is actually quite close to F♯4
        // (370 Hz) — between D minor's F (349.23) and D major's F♯.
        // In drone music this "neutral third" is the classic Western
        // pedal-tone sound. Locks visually with the brass pad.
        let stringScale: [Double] = [146.83, 220.26, 293.66, 367.10]

        // Note events spaced 6.0…10.0 s apart, each sustained 5.0…8.5 s.
        // Notes overlap heavily — at any moment one note is decaying
        // while the next is rising — which is what fills the gaps
        // between events without needing an amplitude LFO on the pad.
        var notes: [(start: Double, freq: Double, dur: Double)] = []
        var t: Double = 0
        var rng = SystemRandomNumberGenerator()
        while t < durationSeconds {
            let freq = stringScale.randomElement(using: &rng) ?? 220.26
            let dur = Double.random(in: 5.0...8.5, using: &rng)
            notes.append((start: t, freq: freq, dur: dur))
            t += Double.random(in: 6.0...10.0, using: &rng)
        }

        // Wood tom hits on irregular boundaries — kept but more sparse,
        // 2-3 hits per loop.
        var toms: [Double] = []
        var tt: Double = Double.random(in: 3.0...6.0, using: &rng)
        while tt < durationSeconds - 1 {
            toms.append(tt)
            tt += Double.random(in: 7.5...11.0, using: &rng)
        }

        guard let channels = buffer.floatChannelData else { return buffer }

        var windLP1: Double = 0
        var windLP2: Double = 0

        let padRoot: Double = 73.42      // D2
        let padOctave: Double = 146.83   // D3 — 2× root, exact harmonic
        let padTwelfth: Double = 220.26  // A3 — 3× root, exact harmonic

        for i in 0..<Int(frameCount) {
            let time = Double(i) / sampleRate
            var sample: Double = 0

            // --- Pad: pure harmonic-series drone, no modulation ---
            // Root strongest, octave a touch quieter, twelfth quieter
            // still. Falloff matches a damped pedal organ / sustained
            // horn section. All three are integer multiples of the
            // root, so there is nothing to beat with anything else.
            sample += sin(2 * .pi * padRoot    * time) * 0.090
            sample += sin(2 * .pi * padOctave  * time) * 0.045
            sample += sin(2 * .pi * padTwelfth * time) * 0.025

            // --- Note voices: pure sustained drones, no vibrato ---
            // A simple fundamental + 2nd harmonic (1/2 amplitude). The
            // 2nd harmonic enters slightly after the fundamental so the
            // note "opens up" rather than appearing fully formed.
            for note in notes {
                let nt = time - note.start
                if nt < 0 || nt > note.dur { continue }
                let attack = 1 - exp(-nt * 0.75)         // ~1.4 s attack
                let release = exp(-nt / max(0.4, note.dur * 0.85))
                let env = attack * release
                let f = note.freq
                sample += sin(2 * .pi * f * nt)       * env * 0.065
                // 2nd harmonic enters with its own slower attack so the
                // timbre evolves over the note's life rather than
                // sounding identical from t=0.
                let secondHarmonicAttack = 1 - exp(-nt * 0.45)
                sample += sin(2 * .pi * f * 2 * nt)   * env * 0.022 * secondHarmonicAttack
            }

            // --- Low tom hits (unchanged) ---
            for tom in toms {
                let dt = time - tom
                if dt < 0 || dt > 0.35 { continue }
                let pitchEnv = exp(-dt * 14)
                let f = 60.0 + 60.0 * pitchEnv
                let amp = exp(-dt * 6.0) * 0.28
                sample += sin(2 * .pi * f * dt) * amp
                if dt < 0.015 {
                    sample += Double.random(in: -1...1) * (1 - dt / 0.015) * 0.07
                }
            }

            // --- Prairie wind — single slow gust, no flutter ---
            // Two cascaded one-pole low-passes over white noise →
            // pink-ish hush. ONE gust LFO at 14 s per cycle. The 3.3 s
            // flutter LFO is gone — it was the closest LFO to
            // perceptual "wavery" range, and at depth 0.3 it was
            // contributing to the wawa feel.
            let rawNoise = Double.random(in: -1...1)
            windLP1 = windLP1 * 0.93 + rawNoise * 0.07
            windLP2 = windLP2 * 0.85 + windLP1 * 0.15
            let gust = 0.55 + 0.45 * sin(2 * .pi * (1.0 / 14.0) * time)
            sample += windLP2 * 0.060 * gust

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
