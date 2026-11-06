import Foundation
@preconcurrency import AVFoundation
import Combine
import UIKit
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
    private(set) var sfxPlayers: [AVAudioPlayerNode] = []
    private(set) var sfxFormat: AVAudioFormat?
    private var nextSFXIndex = 0
    private static let sfxPoolSize = 4

    /// Pre-synthesised SFX buffer cache. Each `SFXGenerator.<…>` call
    /// computes 7-40 k samples through a 4-6 layer per-sample math chain
    /// (noise + multiple sins/exps + cascaded lowpass filters). At ~70 k
    /// samples per shot (triggerBreak + brassEject + boltCycle + impact)
    /// that was 50-200 ms of synchronous main-thread CPU on every release
    /// — the exact "game locks up after taking a shot" the user reports.
    /// We pre-build all of these ONCE on a background queue during
    /// `init` and store the buffers here; `playRelease` / `playImpact`
    /// look them up and just `scheduleBuffer` on the audio engine, which
    /// is microseconds. The synthesis is deterministic except for the
    /// noise component, and reusing the same noise pattern shot-to-shot
    /// is imperceptible. Filled async — until it's populated the
    /// fallbacks at the bottom of each play* path synth on-demand
    /// (covering the very first second after launch).
    private var cachedTriggerBreak: AVAudioPCMBuffer?
    private var cachedBrassEject: AVAudioPCMBuffer?
    private var cachedBoltCycle: AVAudioPCMBuffer?
    private var cachedMiss: AVAudioPCMBuffer?
    private var cachedGlassBreak: AVAudioPCMBuffer?
    /// Thwack buffers keyed by score (1...11). intensity = score / 11
    /// inside SFXGenerator.thwack — there are only 11 buckets to cache.
    private var cachedThwack: [Int: AVAudioPCMBuffer] = [:]
    /// Foam-thud buffers for animal impacts. Same 1...11 score
    /// bucketing as thwack; intensity scales body resonance.
    private var cachedFoamThud: [Int: AVAudioPCMBuffer] = [:]

    /// Sample rate the cache above was synthesised at. `buildSFXPool`
    /// re-runs the prewarm whenever the pool reconnects at a different
    /// rate — otherwise every cached buffer would fail `playOneShot`'s
    /// format check after a route change and the game would go silent.
    private(set) var cachedSFXRate: Double = 0

    @Published var musicEnabled: Bool = true {
        didSet {
            if musicEnabled { startAmbient() } else { musicPlayer?.stop() }
        }
    }
    @Published var sfxEnabled: Bool = true

    /// False from didEnterBackground until didBecomeActive. While false,
    /// NO audio may start: SFX are suppressed and `startAmbient` defers.
    /// A game sound audibly playing from the background (the opponent-
    /// turn replay arriving via a Game Center push) preceded the reported
    /// background crash — audio must follow the same scene-phase gate as
    /// the SceneKit replay.
    private var isAppActive = true
    /// Whether ambient music was playing when the app backgrounded, so
    /// the next foreground can resume it (and ONLY it — if the music was
    /// intentionally stopped, e.g. at the results screen, it stays off).
    private var resumeAmbientOnActivate = false
    /// Whether the procedural ambient loop is currently running.
    private var ambientActive = false

    init() {
        self.mainMixer = engine.mainMixerNode
        configureSession()
        buildSFXPool()
        // On Mac Catalyst (and occasionally iOS) the engine's output
        // format can change mid-flight — external display attach,
        // AirPlay route change, audio device switch. When that happens
        // the SFX pool's connection format becomes stale and the next
        // `scheduleBuffer` would throw. Rebuild on the change notification.
        // The handler hops to the main actor, so rebuilds never interleave
        // with each other or with SFX playback; and if the change arrives
        // while no output hardware is available (backgrounded, mid route
        // change) the pool stays empty until the next SFX or foreground —
        // see `AVAudioFormat.isUsableForConnection`.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleEngineConfigChange),
            name: .AVAudioEngineConfigurationChange,
            object: engine
        )
        // Background gating — see `isAppActive`.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        // The SFX cache prewarm (see `cachedTriggerBreak`) is kicked off by
        // `buildSFXPool` above, and again whenever the pool reconnects at a
        // different sample rate (`cachedSFXRate`).
    }

    @objc nonisolated private func handleDidEnterBackground(_ note: Notification) {
        Task { @MainActor in self.suspendForBackground() }
    }

    @objc nonisolated private func handleDidBecomeActive(_ note: Notification) {
        Task { @MainActor in self.resumeForForeground() }
    }

    /// Stop all audio for the background stay: remember whether ambient
    /// was playing, stop it, and pause the engine so nothing renders
    /// audio while the app isn't active.
    private func suspendForBackground() {
        isAppActive = false
        resumeAmbientOnActivate = ambientActive
        stopAmbient()
        if engine.isRunning { engine.pause() }
    }

    /// Re-open the audio gate; resume ambient only if it was playing
    /// when the app left the foreground (or a backgrounded
    /// `startAmbient` deferred to now).
    private func resumeForForeground() {
        isAppActive = true
        // A config change that fired in the background may have found no
        // output hardware and left the pool empty; the hardware is back now.
        ensureSFXPool()
        if resumeAmbientOnActivate {
            resumeAmbientOnActivate = false
            startAmbient()
        }
    }

    /// Pre-synthesise every SFX buffer the game uses on a background
    /// queue, then hop back to main to populate the cache fields. Cost
    /// is paid once at app launch (a few hundred ms off-main), and
    /// every subsequent shot becomes a free cache lookup instead of a
    /// 70 k-sample synthesis on the main thread.
    private func prewarmSFXCache() {
        let rate = sfxSampleRate
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let trigger = SFXGenerator.triggerBreak(sampleRate: rate)
            let brass   = SFXGenerator.brassEject(sampleRate: rate)
            let bolt    = SFXGenerator.boltCycle(sampleRate: rate)
            let miss    = SFXGenerator.miss(sampleRate: rate)
            let glass   = SFXGenerator.glassBreak(sampleRate: rate)
            // 11 thwack buckets — score 1 → score 11. score 0 is miss
            // and uses the `miss` buffer, not thwack.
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
                self.cachedSFXRate = rate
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

    @objc nonisolated private func handleEngineConfigChange(_ note: Notification) {
        // GameCenterManager-style hop to MainActor for our @MainActor state.
        Task { @MainActor in self.rebuildSFXPoolAfterConfigChange() }
    }

    /// Detach the existing SFX players and rebuild against the engine's
    /// current output format. Idempotent — safe to call multiple times.
    /// If the output node reports no usable format right now, the pool is
    /// left empty and rebuilt lazily (`ensureSFXPool`).
    private func rebuildSFXPoolAfterConfigChange() {
        rebuildSFXPool(connecting: engine.outputNode.outputFormat(forBus: 0))
    }

    /// The config-change rebuild with the hardware format passed in, so a
    /// test can drive it with whatever the output node might report.
    func rebuildSFXPool(connecting format: AVAudioFormat) {
        for player in sfxPlayers {
            if player.isPlaying { player.stop() }
            engine.detach(player)
        }
        sfxPlayers.removeAll()
        sfxFormat = nil
        buildSFXPool(connecting: format)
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
        buildSFXPool(connecting: engine.outputNode.outputFormat(forBus: 0))
    }

    /// Connects the pool with `format`. With a format the engine would
    /// reject (0 Hz / 0 channels: no output hardware at the moment) the
    /// pool is left empty rather than aborting the process — the crash
    /// this guards against is described on `isUsableForConnection`.
    func buildSFXPool(connecting format: AVAudioFormat) {
        guard format.isUsableForConnection else {
            sfxFormat = nil
            return
        }
        sfxFormat = format
        for _ in 0..<Self.sfxPoolSize {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: mainMixer, format: format)
            sfxPlayers.append(p)
        }
        // The cache must match the connection rate (see `cachedSFXRate`).
        if format.sampleRate != cachedSFXRate { prewarmSFXCache() }
    }

    /// Build the pool if an earlier attempt found no usable output format.
    /// Cheap no-op while the pool exists.
    func ensureSFXPool() {
        guard sfxPlayers.isEmpty else { return }
        buildSFXPool()
    }

    func startAmbient() {
        guard musicEnabled else { return }
        #if DEBUG
        if UITestMode.isActive { return }   // UI tests run silent
        #endif
        // Never start the audio unit from the background — defer to the
        // next didBecomeActive (scene-phase audio gate).
        guard isAppActive else {
            resumeAmbientOnActivate = true
            return
        }
        // Re-activate the AVAudioSession. `.ambient` sessions can be
        // deactivated by the system while the app is foregrounded — most
        // reliably between matches, when `stopAmbient()` ran at finishMatch
        // and nothing else was driving the audio unit. After that, the
        // engine still reports `isRunning == true` but the underlying
        // RemoteIO unit is suspended; calling `player.play()` raises an
        // NSException out of AVAudioPlayerNodeImpl::StartImpl. Bouncing the
        // session active here brings the unit back before we ask the
        // player to start.
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        if musicPlayer == nil {
            // nil while the output node has no usable format (see
            // `isUsableForConnection`); the next startAmbient retries.
            guard let player = ProceduralMusicPlayer(engine: engine, mixer: mainMixer) else { return }
            musicPlayer = player
        }
        musicPlayer?.start()
        ambientActive = true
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
        ambientActive = false
    }

    // MARK: - SFX

    func playRelease() {
        guard sfxEnabled else { return }
        // Rifle shot: muzzle report + supersonic crack first, then a brass
        // eject ~280 ms after, and the bolt-cycle starts ~750 ms after.
        // ALL three buffers come from the prewarmed cache so the shot
        // path doesn't synthesise on main. If the cache somehow isn't
        // populated yet (extremely early shots within the first ~200 ms
        // after launch), we fall back to sync synth — accepting a one-
        // time freeze for the very first shot is fine; the subsequent
        // ones get the cached buffer.
        let rate = sfxSampleRate
        let trigger = cachedTriggerBreak ?? SFXGenerator.triggerBreak(sampleRate: rate)
        let brass   = cachedBrassEject  ?? SFXGenerator.brassEject(sampleRate: rate)
        let bolt    = cachedBoltCycle   ?? SFXGenerator.boltCycle(sampleRate: rate)
        playOneShot(generator: trigger)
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

    /// Target-aware impact playback.
    ///   * Miss      → dirt thud regardless of what was missed.
    ///   * Bottle    → glass shatter.
    ///   * **Animal → foam thud.** Earlier builds reused the steel
    ///     `thwack` SFX for animals, which mixes a chest-felt sub-
    ///     thump + sharp click and ended up reading as a "fleshy
    ///     bullet hit". 3D archery / hunting targets are foam blocks
    ///     — `foamThud` rebuilds the impact around that character
    ///     (mid-band surface shock + damped foam body, no sub-thump).
    ///   * Steel / Olympic → bright steel ring (`thwack`).
    func playImpact(score: Int, target: TargetKind?) {
        guard sfxEnabled else { return }
        let rate = sfxSampleRate

        if score == 0 {
            playOneShot(generator: cachedMiss ?? SFXGenerator.miss(sampleRate: rate))
            return
        }

        if let target, target.isBottle {
            playOneShot(generator: cachedGlassBreak ?? SFXGenerator.glassBreak(sampleRate: rate))
            return
        }

        let bucket = max(1, min(11, score))
        if let target, target.isAnimal {
            let foam = cachedFoamThud[bucket]
                ?? SFXGenerator.foamThud(intensity: Double(bucket) / 11.0, sampleRate: rate)
            playOneShot(generator: foam)
            return
        }

        // Steel / Olympic — bright steel ring. Falls back to live
        // synth for any score outside the 1...11 cache band.
        let thwack = cachedThwack[bucket]
            ?? SFXGenerator.thwack(intensity: Double(bucket) / 11.0, sampleRate: rate)
        playOneShot(generator: thwack)
    }

    /// Direct glass-break trigger, exposed so the scene layer can fire it
    /// in lockstep with the shatter particle system.
    func playGlassBreak() {
        guard sfxEnabled else { return }
        playOneShot(generator: cachedGlassBreak ?? SFXGenerator.glassBreak(sampleRate: sfxSampleRate))
    }

    /// Play the bolt cycle alone — exposed in case a future caller wants
    /// to drive it independently (e.g. a "ready to shoot" cue or a chamber-
    /// check from the menu).
    func playBoltCycle() {
        guard sfxEnabled else { return }
        playOneShot(generator: cachedBoltCycle ?? SFXGenerator.boltCycle(sampleRate: sfxSampleRate))
    }

    /// Play the brass eject "ting" alone.
    func playBrassEject() {
        guard sfxEnabled else { return }
        playOneShot(generator: cachedBrassEject ?? SFXGenerator.brassEject(sampleRate: sfxSampleRate))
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
    var sfxSampleRate: Double {
        if let rate = sfxFormat?.sampleRate, rate > 0 { return rate }
        let live = engine.outputNode.outputFormat(forBus: 0).sampleRate
        return live > 0 ? live : 44_100
    }

    /// Pick the next player node in the pool (round-robin), stop it if it
    /// was still playing the last buffer, and schedule the new one. No graph
    /// mutations.
    private func playOneShot(generator: AVAudioPCMBuffer) {
        // Scene-phase audio gate: no SFX may start while backgrounded
        // (replay sounds audibly leaking from the background preceded
        // the reported crash).
        guard isAppActive else { return }
        #if DEBUG
        if UITestMode.isActive { return }   // UI tests run silent
        #endif
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        ensureSFXPool()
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
