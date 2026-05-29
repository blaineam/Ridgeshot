import Foundation
@preconcurrency import AVFoundation
import Combine
import RidgeshotCore

/// Owns the AVAudioEngine, drives procedural music + SFX. SwiftUI keeps a
/// single instance in the environment so any view can call `play*` cheaply.
///
/// Audio-glitch story:
///   The earlier implementation mutated the engine graph on EVERY SFX call
///   (`attach`/`connect` a fresh `AVAudioPlayerNode` per shot, then `detach`
///   on completion). On iOS 26 those hot graph edits show up as audible
///   static / crackle in the procedural music for ~1 second, especially
///   right after any main-thread spike (e.g. a route change). Fix:
///     1) Pre-allocate a small POOL of player nodes at init, attached and
///        connected exactly once. Each SFX picks an idle node, schedules
///        its buffer, plays. No graph edits at SFX time.
///     2) Bump the IO buffer duration so the audio thread has more
///        headroom against main-thread stalls (route transitions, scene
///        init, SwiftUI body reevaluations).
///     3) Configure the AVAudioSession with `.longFormAudio` mode on top
///        of `.ambient` + `.mixWithOthers` — gives iOS a hint to keep our
///        audio buffers stable across UI transitions.
@MainActor
final class AudioManager: ObservableObject {

    private let engine = AVAudioEngine()
    private let mainMixer: AVAudioMixerNode
    private var musicPlayer: ProceduralMusicPlayer?
    /// Pool of pre-attached SFX player nodes. SFX picks an idle one and
    /// schedules its buffer — no per-shot graph mutation.
    private var sfxPlayers: [AVAudioPlayerNode] = []
    private var sfxFormat: AVAudioFormat?
    private var nextSFXIndex = 0
    private static let sfxPoolSize = 4

    @Published var musicEnabled: Bool = true {
        didSet {
            if musicEnabled { startAmbient() } else { musicPlayer?.stop() }
        }
    }
    @Published var sfxEnabled: Bool = true

    init() {
        self.mainMixer = engine.mainMixerNode
        configureSession()
        buildSFXPool()
        // On Mac Catalyst (and occasionally iOS) the engine's output
        // format can change mid-flight — external display attach,
        // AirPlay route change, audio device switch. When that happens
        // the SFX pool's connection format becomes stale and the next
        // `scheduleBuffer` would throw. Rebuild on the change notification.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleEngineConfigChange),
            name: .AVAudioEngineConfigurationChange,
            object: engine
        )
    }

    @objc nonisolated private func handleEngineConfigChange(_ note: Notification) {
        // GameCenterManager-style hop to MainActor for our @MainActor state.
        Task { @MainActor in self.rebuildSFXPoolAfterConfigChange() }
    }

    /// Detach the existing SFX players and rebuild against the engine's
    /// current output format. Idempotent — safe to call multiple times.
    private func rebuildSFXPoolAfterConfigChange() {
        for player in sfxPlayers {
            if player.isPlaying { player.stop() }
            engine.detach(player)
        }
        sfxPlayers.removeAll()
        sfxFormat = nil
        buildSFXPool()
        // The music player needs its connection format refreshed too,
        // but it stays in sync because its `scheduleBuffer` is called
        // from the same `engine.outputNode.outputFormat(forBus: 0)`
        // we read inside `ProceduralMusicPlayer.scheduleNextLoop`.
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            // Note: previously this set setPreferredIOBufferDuration(0.023)
            // to give the audio thread headroom against main-thread stalls,
            // but on iOS 26 that appears to interact badly with view
            // transitions — audio occasionally stops AND the UI freezes.
            // Letting the system pick the buffer size is safer; the SFX
            // player pool (no per-shot graph mutation) handles the original
            // glitch on its own.
            try session.setActive(true)
        } catch {
            // Non-fatal: the game still plays silently.
        }
    }

    /// Pre-attach + connect a small pool of SFX player nodes ONCE. SFX
    /// playback then just picks an idle node and schedules a buffer — no
    /// graph mutation during a live session, which is what caused the
    /// crackle in the music.
    private func buildSFXPool() {
        let format = engine.outputNode.outputFormat(forBus: 0)
        sfxFormat = format
        for _ in 0..<Self.sfxPoolSize {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: mainMixer, format: format)
            sfxPlayers.append(p)
        }
    }

    func startAmbient() {
        guard musicEnabled else { return }
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        if musicPlayer == nil {
            musicPlayer = ProceduralMusicPlayer(engine: engine, mixer: mainMixer)
        }
        musicPlayer?.start()
    }

    /// Pause the procedural ambient music. Called at match end so the
    /// music's 24-second loop-boundary scheduling doesn't compete with
    /// SwiftUI's ResultsView compose work on the main thread (the user
    /// observed the results screen rendering only after the music briefly
    /// stopped — turned out to be the music's `scheduleNextLoop` main-
    /// queue hop colliding with the route-swap compose).
    ///
    /// Idempotent. Music will resume on next `startAmbient()` (e.g. on
    /// return to menu via `session.returnToMenu()` → user navigates back
    /// to game).
    func stopAmbient() {
        musicPlayer?.stop()
    }

    // MARK: - SFX

    func playRelease() {
        guard sfxEnabled else { return }
        // Rifle shot: muzzle report + supersonic crack first, then a brass
        // eject ~280 ms after, and the bolt-cycle starts ~750 ms after.
        // Scheduling them at-time (rather than nested asyncAfter chains)
        // keeps the timing tight without the main-thread overhead of three
        // separate dispatch hops per shot.
        let rate = sfxSampleRate
        playOneShot(generator: SFXGenerator.bowstringRelease(sampleRate: rate))
        let brass = SFXGenerator.brassEject(sampleRate: rate)
        let bolt  = SFXGenerator.boltCycle(sampleRate: rate)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            self?.playOneShot(generator: brass)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { [weak self] in
            self?.playOneShot(generator: bolt)
        }
    }

    func playImpact(score: Int) {
        playImpact(score: score, target: nil)
    }

    /// Target-aware impact playback. Bottles get a glass-shatter cue on
    /// hit; steel plates still use the bright `thwack` ring (the SFX was
    /// already designed as a steel ping); animals + Olympic continue to
    /// use the same intensity-mapped thwack as before. A miss is always
    /// the dirt thud regardless of what was missed.
    func playImpact(score: Int, target: TargetKind?) {
        guard sfxEnabled else { return }

        if score == 0 {
            playOneShot(generator: SFXGenerator.miss(sampleRate: sfxSampleRate))
            return
        }

        if let target, target.isBottle {
            playOneShot(generator: SFXGenerator.glassBreak(sampleRate: sfxSampleRate))
            return
        }

        let intensity = Double(score) / 11.0
        playOneShot(generator: SFXGenerator.thwack(intensity: intensity, sampleRate: sfxSampleRate))
    }

    /// Direct glass-break trigger, exposed so the scene layer can fire it
    /// in lockstep with the shatter particle system.
    func playGlassBreak() {
        guard sfxEnabled else { return }
        playOneShot(generator: SFXGenerator.glassBreak(sampleRate: sfxSampleRate))
    }

    /// Play the bolt cycle alone — exposed in case a future caller wants
    /// to drive it independently (e.g. a "ready to shoot" cue or a chamber-
    /// check from the menu).
    func playBoltCycle() {
        guard sfxEnabled else { return }
        playOneShot(generator: SFXGenerator.boltCycle(sampleRate: sfxSampleRate))
    }

    /// Play the brass eject "ting" alone.
    func playBrassEject() {
        guard sfxEnabled else { return }
        playOneShot(generator: SFXGenerator.brassEject(sampleRate: sfxSampleRate))
    }

    // MARK: - Helpers

    /// Sample rate the SFX pool was CONNECTED with — buffers MUST be
    /// generated at this rate so `scheduleBuffer` doesn't reject them
    /// with an NSException ("required condition is false: format must
    /// match output format"). On Mac Catalyst the engine's output
    /// format sample rate can drift after init (external display
    /// attach, audio device switch) but the player's connection format
    /// is fixed until the engine config changes — using the cached
    /// `sfxFormat` keeps the buffer and the connection in agreement.
    ///
    /// Used to crash on Mac with an AVAudioPlayerNode exception inside
    /// `scheduleBuffer` because `engineSampleRate` read the live
    /// 48 kHz output rate while the player was still connected at
    /// 44.1 kHz from init. Now we read the cached rate.
    private var sfxSampleRate: Double {
        sfxFormat?.sampleRate
            ?? engine.outputNode.outputFormat(forBus: 0).sampleRate
    }

    /// Pick the next player node in the pool (round-robin), stop it if it
    /// was still playing the last buffer, and schedule the new one. No graph
    /// mutations.
    private func playOneShot(generator: AVAudioPCMBuffer) {
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        guard !sfxPlayers.isEmpty else { return }

        // Belt-and-braces format check. If the buffer's format somehow
        // diverges from what the player is connected with (e.g. an
        // AVAudioEngineConfigurationChange we haven't yet handled)
        // skip scheduling — better silent than a hard NSException crash
        // on Mac Catalyst.
        if let want = sfxFormat,
           generator.format.sampleRate != want.sampleRate
            || generator.format.channelCount != want.channelCount {
            return
        }

        let player = sfxPlayers[nextSFXIndex]
        nextSFXIndex = (nextSFXIndex + 1) % sfxPlayers.count

        // If this slot is mid-playback (rapid-fire SFX), stop it first so
        // the new buffer queues cleanly. stop() also flushes scheduled
        // buffers — that's fine, the old SFX is done with as far as the
        // player's concerned.
        if player.isPlaying { player.stop() }
        player.scheduleBuffer(generator, at: nil, options: [], completionHandler: nil)
        player.play()
    }
}
