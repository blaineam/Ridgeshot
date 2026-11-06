import Foundation
@preconcurrency import AVFoundation
import RidgeshotCore

/// Lightweight SFX engine for the iMessage extension. Mirrors the main
/// app's `AudioManager` SFX path (cached buffer pool, no per-shot graph
/// mutation, prewarm off-main) but skips procedural music — the bubble's
/// audio session is fragile enough that we don't want a 24 s synth loop
/// scheduling in the background.
///
/// Apple's iMessage extension audio constraints:
///   * The host Messages app owns the audio session. We don't activate
///     it ourselves — that just steals foreground audio from anything
///     else playing on the phone. Instead we set `.ambient` +
///     `.mixWithOthers` so our SFX plays at low priority alongside
///     anyone else.
///   * Buffer scheduling MUST match the audio engine's connection
///     format. The main app's prewarm covers this; we do the same.
///
/// Lifecycle: created when InMessageGameView's `Content` materialises,
/// dropped when the user backs out. Buffer prewarm spawns one off-main
/// Task at init that populates the cache; until then the play* methods
/// no-op rather than synth on main (the bubble cold-starts are sensitive
/// enough that a 70 k-sample synthesis would lock the UI).
@MainActor
final class InMessageAudio {

    private let engine = AVAudioEngine()
    private let mixer: AVAudioMixerNode
    private var players: [AVAudioPlayerNode] = []
    private var sfxFormat: AVAudioFormat?
    /// Sample rate the cache was synthesised at; `buildPool` re-runs the
    /// prewarm when the pool connects at a different rate (same reason as
    /// `AudioManager.cachedSFXRate`).
    private var cachedRate: Double = 0
    private var nextPlayer = 0
    private static let poolSize = 3

    // Cached SFX buffers — populated off-main on init, looked up by
    // play* calls instead of synthesised on the main thread.
    private var cachedTriggerBreak: AVAudioPCMBuffer?
    private var cachedBrassEject: AVAudioPCMBuffer?
    private var cachedBoltCycle: AVAudioPCMBuffer?
    private var cachedMiss: AVAudioPCMBuffer?
    private var cachedGlassBreak: AVAudioPCMBuffer?
    private var cachedThwack: [Int: AVAudioPCMBuffer] = [:]
    private var cachedFoamThud: [Int: AVAudioPCMBuffer] = [:]

    init() {
        self.mixer = engine.mainMixerNode
        configureSession()
        buildPool()   // also kicks off prewarmCache() once the pool is connected
    }

    deinit {
        // Best-effort: stop the engine when this instance disappears.
        // Don't crash if it was already torn down by the extension
        // lifecycle (the host can shut audio down mid-game).
        let e = self.engine
        Task { @MainActor in
            if e.isRunning { e.stop() }
        }
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            // .ambient + mixWithOthers — never steal audio focus from
            // whatever the user already had playing. Messages is the
            // host; we play SFX over the top at the system mix level.
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // Non-fatal — game plays silently.
        }
    }

    /// Leaves the pool empty when the output node reports no usable
    /// format (no output hardware right now); `scheduleOneShot` retries.
    /// Connecting with that format would abort the extension — see
    /// `AVAudioFormat.isUsableForConnection`.
    private func buildPool() {
        guard players.isEmpty else { return }
        let format = engine.outputNode.outputFormat(forBus: 0)
        guard format.isUsableForConnection else {
            sfxFormat = nil
            return
        }
        sfxFormat = format
        for _ in 0..<Self.poolSize {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: mixer, format: format)
            players.append(p)
        }
        if format.sampleRate != cachedRate { prewarmCache() }
    }

    private func prewarmCache() {
        let live = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let rate = sfxFormat?.sampleRate ?? (live > 0 ? live : 44_100)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let trigger = SFXGenerator.triggerBreak(sampleRate: rate)
            let brass   = SFXGenerator.brassEject(sampleRate: rate)
            let bolt    = SFXGenerator.boltCycle(sampleRate: rate)
            let miss    = SFXGenerator.miss(sampleRate: rate)
            let glass   = SFXGenerator.glassBreak(sampleRate: rate)
            var thwacks: [Int: AVAudioPCMBuffer] = [:]
            var foams: [Int: AVAudioPCMBuffer] = [:]
            for score in 1...11 {
                let intensity = Double(score) / 11.0
                thwacks[score] = SFXGenerator.thwack(intensity: intensity, sampleRate: rate)
                foams[score] = SFXGenerator.foamThud(intensity: intensity, sampleRate: rate)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                // A later rebuild may have reconnected the pool at another rate; that
                // rebuild's own prewarm lands instead of this stale one.
                guard rate == (self.sfxFormat?.sampleRate ?? rate) else { return }
                self.cachedRate = rate
                self.cachedTriggerBreak = trigger
                self.cachedBrassEject = brass
                self.cachedBoltCycle = bolt
                self.cachedMiss = miss
                self.cachedGlassBreak = glass
                self.cachedThwack = thwacks
                self.cachedFoamThud = foams
            }
        }
    }

    // MARK: - Playback

    func playRelease() {
        guard let trigger = cachedTriggerBreak else { return }
        scheduleOneShot(trigger)
        if let brass = cachedBrassEject {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
                self?.scheduleOneShot(brass)
            }
        }
        if let bolt = cachedBoltCycle {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
                self?.scheduleOneShot(bolt)
            }
        }
    }

    func playImpact(score: Int, target: TargetKind) {
        if score == 0, let miss = cachedMiss {
            scheduleOneShot(miss)
            return
        }
        if target.isBottle, let glass = cachedGlassBreak {
            scheduleOneShot(glass)
            return
        }
        let bucket = max(1, min(11, score))
        // Animals get the foam thud; steel + Olympic keep the bright
        // steel ring (`thwack`). Mirrors AudioManager.playImpact.
        if target.isAnimal, let foam = cachedFoamThud[bucket] {
            scheduleOneShot(foam)
            return
        }
        if let thwack = cachedThwack[bucket] {
            scheduleOneShot(thwack)
        }
    }

    private func scheduleOneShot(_ buffer: AVAudioPCMBuffer) {
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        buildPool()   // no-op once built; retries after an unusable format
        guard !players.isEmpty else { return }
        // Belt-and-braces format check (same defence as AudioManager).
        if let want = sfxFormat,
           buffer.format.sampleRate != want.sampleRate
            || buffer.format.channelCount != want.channelCount {
            return
        }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        if player.isPlaying { player.stop() }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }
}
