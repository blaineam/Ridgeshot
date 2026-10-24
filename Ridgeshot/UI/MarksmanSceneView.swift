import SwiftUI
import SceneKit
import OSLog
import simd
import UIKit
import RidgeshotCore

/// Wraps the SceneKit MarksmanScene as a SwiftUI view and observes the engine
/// directly so every @Published change (aimProgress, sway, aim, stage) propagates
/// into updateUIView and the SceneKit-side per-frame state stays in sync.
struct MarksmanSceneView: UIViewRepresentable {

    @ObservedObject var engine: ShotEngine
    let fireTrigger: Bool
    let shot: Shot?
    let resetNonce: Int          // bump to ask the scene to reload the next round
    let shooterRifleColorHex: String   // hex colour of the currently shooting player's rifle
    let shooterTrailColorRaw: String   // BulletTrailColor raw value for the active shooter
    /// Called at the IMPACT moment (not at follow-cam completion) when
    /// the shot is cinematic (score >= 8). Passes the score + target so
    /// the caller can fire the right impact SFX (thwack / glass / etc.)
    /// the instant the bullet arrives — when the camera is close-up —
    /// instead of 1.5 s later after the follow-cam HOLD + RETURN
    /// finishes. Non-cinematic shots leave this nil and the caller
    /// plays the SFX from the regular `onShotLanded` completion.
    let onImpactSFX: ((Int, TargetKind) -> Void)?
    let onShotLanded: () -> Void

    /// **Opponent's previous shot, queued as a cinematic replay.**
    /// When non-nil, the scene plays the opponent's trajectory (with
    /// their tracer / bullet-hole colour) before the local player
    /// gets to aim. The replayed shot may be at a different station
    /// than the current one — the Coordinator handles temporarily
    /// swapping the SCN scene to the replay shot's station and
    /// restoring the current station afterwards. Setting this back
    /// to nil after a replay completes is the caller's
    /// responsibility — Coordinator tracks the last replayed shot id
    /// internally so the same Shot doesn't replay twice.
    let replayShot: Shot?
    /// Opponent's `BulletTrailColor` raw value — used for the replay
    /// tracer + bullet-hole decal so the player can visually
    /// distinguish "your shot" from "their shot" on the target face.
    let opponentTrailColorRaw: String?
    /// Called when the replay's bullet leaves the muzzle so the host
    /// can play the rifle/release SFX. Mirrors the live-shot path
    /// where the host plays it from `startBulletFlight`.
    let onReplayReleaseSFX: (() -> Void)?
    let onReplayDone: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(station: engine.station,
                    onImpactSFX: onImpactSFX,
                    onShotLanded: onShotLanded)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = RangeSCNView()
        view.scene = context.coordinator.scene
        view.allowsCameraControl = false
        view.backgroundColor = .black
        view.rendersContinuously = true
        // **No more 60 fps cap.** ProMotion devices (iPhone 13 Pro+, iPad
        // Pro 2017+) render the in-bubble + main-app scene at 120 Hz when
        // we leave preferredFramesPerSecond at the system default. The
        // earlier 60-cap was set when the scene was 14 000 grass blades +
        // 220 trees, where the GPU couldn't always make a 120 Hz frame
        // budget; the staggered decorate pass + smaller grass field
        // (6 000 blades) + lighter tree counts (84 vs 220) brought the
        // per-frame cost down enough that ProMotion runs comfortably,
        // and the user feedback was specifically that the cinematic
        // follow-cam felt choppy at 60 — a 60 Hz frame on a 120 Hz
        // screen judders every other refresh, which is exactly what
        // they were seeing. Setting the value to 0 tells SceneKit "no
        // explicit preference" so it aligns with the screen's native
        // refresh rate.
        view.preferredFramesPerSecond = 0
        // MSAA 4X was the dominant GPU cost on a fragment-heavy scene
        // (mountain rings + tree canopies fill most of the screen). The
        // low-poly art doesn't have hard silhouette aliasing problems that
        // 4X buys you over 2X. Drop to 2X = ~half the MSAA resolve cost.
        view.antialiasingMode = .multisampling2X
        // Background GPU guard: pause the render loop + scene the moment
        // the app backgrounds and resume on foreground. iOS terminates
        // apps that touch the GPU while backgrounded — combined with the
        // session-level turn-event queue this makes a mid-replay
        // background safe.
        context.coordinator.attachBackgroundPauseObservers(to: view)
        return view
    }

    /// SwiftUI calls this when our UIViewRepresentable is removed from the
    /// view hierarchy. Explicitly nil the SCN scene + stop continuous
    /// rendering so the Metal resources release IMMEDIATELY instead of
    /// piggybacking on a later runloop tick (which was suspected of
    /// causing the watchdog SIGKILL on Results→Menu).
    static func dismantleUIView(_ uiView: SCNView, coordinator: Coordinator) {
        // Stop the render loop first so nothing else fires on this view.
        uiView.rendersContinuously = false
        uiView.delegate = nil

        // The SCNScene we built holds 400+ nodes (trees, grass, mountains,
        // animal composite, rifle rig, fog, lights). Releasing all that
        // synchronously on the main thread was a major cause of the
        // "10-second freeze" between Results→Menu / Results→Rematch
        // button taps: SwiftUI calls dismantleUIView on the main thread,
        // and the dropped reference triggers the entire node tree's
        // teardown right then.
        //
        // Hand the scene reference off to a background queue so the
        // deep release happens off-main. The Coordinator also drops its
        // ref via dispatch (in `releaseSceneOffMain`).
        coordinator.releaseSceneOffMain(uiView: uiView)
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        // CHEAP in-place reposition of just the things that change per station
        // (target, camera, wind flag, range markers, fog). Rebuilding the whole
        // MarksmanScene was freezing the device because of trees/grass/mountain
        // allocation cost. Theme/timeOfDay/weather are locked at build time —
        // DeterministicRange picks one per match so the data matches.
        //
        // We skip this entirely while a replay is in flight — the
        // replay code temporarily swaps the scene to the opponent's
        // prior station and the SwiftUI-driven update tick would
        // otherwise tear that swap right back out, snapping the
        // scene back to engine.station mid-replay.
        if !context.coordinator.isReplaying,
           context.coordinator.needsStationUpdate(for: engine.station) {
            context.coordinator.applyStationUpdate(for: engine.station)
        }

        // Pull live state from the engine — @ObservedObject guarantees this view
        // re-renders on every @Published change.
        context.coordinator.update(
            stage: engine.stage,
            sightOffset: engine.sightOffset,
            aimAdjust: engine.aimAdjust,
            resetNonce: resetNonce,
            rifleColorHex: shooterRifleColorHex,
            trailColorRaw: shooterTrailColorRaw
        )
        if fireTrigger, let shot = shot, !context.coordinator.didFire {
            context.coordinator.didFire = true
            context.coordinator.fire(shot: shot, onLanded: onShotLanded)
        }
        if !fireTrigger {
            context.coordinator.didFire = false
        }

        // Opponent shot replay — kicks off when GameView assigns a
        // `replayShot` whose id Coordinator hasn't played before. We
        // also gate on `!didFire` so the replay can't preempt the
        // local player's in-flight shot animation.
        if let replay = replayShot,
           let oppColor = opponentTrailColorRaw,
           context.coordinator.replayedShotId != replay.id,
           !context.coordinator.didFire,
           !context.coordinator.inFollowCam {
            context.coordinator.replayedShotId = replay.id
            context.coordinator.replayOpponentShot(
                replay,
                opponentTrailColorRaw: oppColor,
                currentStation: engine.station,
                onReleaseSFX: onReplayReleaseSFX,
                onImpactSFX: onImpactSFX,
                onDone: onReplayDone
            )
        }
    }

    final class Coordinator {
        /// Optional so we can hand the scene off to a bg queue on teardown
        /// without paying for a synchronous replacement scene init on the
        /// main thread (which was the original "10-second freeze" cost —
        /// the SCN scene's recursive node/geometry/material deinit was
        /// blocking SwiftUI's view-swap commit).
        var scene: MarksmanScene!
        var didFire = false
        var inFollowCam = false
        private var station: ShotStation
        private let onShotLanded: () -> Void
        private let onImpactSFX: ((Int, TargetKind) -> Void)?
        private var lastStage: ShotStage = .idle
        private var lastResetNonce: Int = 0
        // Cache the last-applied SCN values so update() can early-out when
        // SwiftUI fires updateUIView for an unrelated @Published change.
        // Without this, every sightOffset tick (60Hz from DisplayLink) was
        // calling setCameraFOV + setAimProgress + an SCNTransaction even
        // when FOV/draw were constant (e.g. while at full draw, both are
        // pinned at their max values but we were still committing
        // transactions every frame).
        private var lastAppliedFOV: CGFloat = -1
        private var lastAppliedDrawProgress: CGFloat = -1
        private var lastAppliedRifleColorHex: String = ""
        private var lastAppliedTrailColorRaw: String = ""
        /// ID of the most-recently played opponent replay. Compared
        /// against `MarksmanSceneView.replayShot.id` in updateUIView to
        /// avoid re-triggering the same replay on every SwiftUI update
        /// tick while the host's state still references it.
        var replayedShotId: UUID?
        /// True while the Coordinator is mid-replay (including any
        /// temporary station swap). updateUIView's
        /// `needsStationUpdate` check gates on this so SwiftUI ticks
        /// can't tear the swap out before the cinematic finishes.
        var isReplaying: Bool = false

        init(station: ShotStation, onImpactSFX: ((Int, TargetKind) -> Void)?, onShotLanded: @escaping () -> Void) {
            self.station = station
            self.scene = MarksmanScene(station: station)
            self.onShotLanded = onShotLanded
            self.onImpactSFX = onImpactSFX
            // Capture the non-optional scene reference now (self.scene is
            // typed `MarksmanScene!` so we have to forcibly unwrap for the
            // bg closure capture — it can't be nil at this point because
            // we just assigned it the line above).
            let scene: MarksmanScene = self.scene
            DispatchQueue.main.async {
                scene.decorate()
            }
        }

        /// Hand the SCN view + scene to `SceneGraveyard`, which dismantles the
        /// node tree in small per-frame slices instead of one long main-thread
        /// stall. Called from dismantleUIView.
        ///
        /// SwiftUI drops the Coordinator strongly right after dismantleUIView,
        /// which used to trigger the SCNScene's recursive deinit cascade
        /// (400+ nodes, hundreds of geometries/materials) synchronously on
        /// the main thread — the dominant cost in the Results→Menu /
        /// Results→Rematch button-tap freeze.
        ///
        /// The Coordinator's own `scene` property is niled so its deinit on
        /// main has nothing left to release.
        func releaseSceneOffMain(uiView: SCNView) {
            detachBackgroundPauseObservers()
            var scenes: [SCNScene] = []
            if let s = uiView.scene { scenes.append(s) }
            if let s = self.scene { scenes.append(s) }
            self.scene = nil
            SceneGraveyard.bury(view: uiView, scenes: scenes)
        }

        // MARK: - Background render pause

        /// SCNView whose render loop we pause on didEnterBackground and
        /// resume on willEnterForeground. Weak: the view outlives us only
        /// via SwiftUI's ownership; we must never extend it.
        private weak var pausedViewTarget: SCNView?
        private var backgroundObserver: NSObjectProtocol?
        private var foregroundObserver: NSObjectProtocol?

        /// Register for background/foreground transitions and gate the
        /// SCNView's continuous rendering + scene actions accordingly.
        /// iOS kills background GPU access, so the render loop and any
        /// in-flight SCNActions (live shot or opponent replay) must be
        /// frozen for the duration of a background stay.
        func attachBackgroundPauseObservers(to view: SCNView) {
            pausedViewTarget = view
            let center = NotificationCenter.default
            backgroundObserver = center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                self?.setRenderingPaused(true)
            }
            foregroundObserver = center.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil, queue: .main
            ) { [weak self] _ in
                self?.setRenderingPaused(false)
            }
        }

        func detachBackgroundPauseObservers() {
            let center = NotificationCenter.default
            if let backgroundObserver { center.removeObserver(backgroundObserver) }
            if let foregroundObserver { center.removeObserver(foregroundObserver) }
            backgroundObserver = nil
            foregroundObserver = nil
            pausedViewTarget = nil
        }

        private func setRenderingPaused(_ paused: Bool) {
            guard let view = pausedViewTarget else { return }
            view.rendersContinuously = !paused
            view.scene?.isPaused = paused
        }

        deinit {
            // Belt-and-braces: dismantleUIView normally detaches, but if
            // SwiftUI drops the Coordinator without it (shouldn't
            // happen), don't leak observers.
            if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
            if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
        }

        /// True if the per-shot mutable fields (distance, target kind, wind)
        /// changed. Theme/timeOfDay/weather are locked per-match and don't
        /// trigger updates here — DeterministicRange already produces a stable
        /// theme/time/weather across all stations in a match.
        func needsStationUpdate(for newStation: ShotStation) -> Bool {
            station.distanceMeters != newStation.distanceMeters
                || station.target != newStation.target
                || station.wind.headingRadians != newStation.wind.headingRadians
                || station.wind.speedMetersPerSecond != newStation.wind.speedMetersPerSecond
        }

        /// Cheap in-place update: move the target node, re-aim the camera,
        /// rebuild the few range markers, re-orient the wind flag. No tree
        /// or grass reallocation. Replaces the old "rebuild whole scene per
        /// shot" path that was freezing devices.
        func applyStationUpdate(for newStation: ShotStation) {
            station = newStation
            scene.updateForStation(newStation)
            inFollowCam = false
        }

        func update(stage: ShotStage, sightOffset: SIMD2<Double>, aimAdjust: SIMD2<Double>, resetNonce: Int, rifleColorHex: String, trailColorRaw: String) {
            handleStageTransition(from: lastStage, to: stage)
            lastStage = stage

            if resetNonce != lastResetNonce {
                lastResetNonce = resetNonce
                scene.reloadNextShot()
                // Player switched — recolour the rifle ONLY when the hex
                // actually changed. setRifleColor walks the rig and recreates
                // materials, so we don't want to do that every reset if it's
                // the same player picking up another round.
                if rifleColorHex != lastAppliedRifleColorHex {
                    scene.setRifleColor(UIColor(hex: rifleColorHex))
                    lastAppliedRifleColorHex = rifleColorHex
                }
                // Same idea for the per-shooter tracer + bullet-hole
                // colour. Only push into SCN when it actually changes
                // so we're not poking material properties on every
                // shot regardless of whether the shooter rotated.
                if trailColorRaw != lastAppliedTrailColorRaw {
                    scene.setTrailColor(BulletTrailColor(rawValue: trailColorRaw) ?? .amber)
                    lastAppliedTrailColorRaw = trailColorRaw
                }
            }

            // Camera/rig updates are skipped during the follow-cam cinematic — the
            // SCNAction drives the camera itself and we'd otherwise fight it every frame.
            if inFollowCam { return }

            // Camera does NOT tilt with sway. The bullseye stays glued to
            // wherever the look(at:) call in MarksmanScene's buildCamera /
            // updateForStation put it (screen centre, by design). DO NOT
            // overwrite eulerAngles here — that would clobber the look(at:)
            // rotation and the camera would point dead horizontal, rendering
            // the bullseye well below screen centre while the pin overlay
            // stays at centre. That was the visible "pin floats above the
            // bullseye" bug. Sway still affects the captured shot, but
            // doesn't move the camera.
            _ = sightOffset
            _ = aimAdjust
            let dist = max(1.0, station.distanceMeters); _ = dist

            // Distance-dependent scope FOV: 6× at 100 yd → 20× at 800 yd.
            // Pulled from AimCalibration so the reticle, drag math, and
            // camera zoom all agree on the magnification for this station.
            let scopeFOV = CGFloat(AimCalibration.holdingFOVDegrees(forDistanceMeters: station.distanceMeters, target: station.target))
            let aimProgress: CGFloat
            let targetFOV: CGFloat
            switch stage {
            case .idle, .fired:
                aimProgress = 0; targetFOV = 60
            case .raising(let p):
                aimProgress = CGFloat(p); targetFOV = 60 - CGFloat(p) * (60 - scopeFOV)
            case .holding, .overheld:
                aimProgress = 1; targetFOV = scopeFOV
            }
            // Only push into SCN when the value actually moved. The drawing
            // case still updates every tick (progress is continuously
            // changing), but .holding / .overheld / .idle now early-out
            // entirely — saving an SCNTransaction commit per frame in the
            // dominant gameplay state (holding at full draw waiting to
            // release).
            if aimProgress != lastAppliedDrawProgress {
                scene.setAimProgress(aimProgress)
                lastAppliedDrawProgress = aimProgress
            }
            if targetFOV != lastAppliedFOV {
                scene.setCameraFOV(targetFOV)
                lastAppliedFOV = targetFOV
            }
        }

        private func handleStageTransition(from old: ShotStage, to new: ShotStage) {
            // If a new shot starts, clear any leaked follow-cam state.
            if case .raising = new {
                inFollowCam = false
            }
            _ = old
        }

        func fire(shot: Shot, onLanded: @escaping () -> Void) {
            // Trajectory sample count cut 96 → 48. The trajectory feeds an
            // SCNAction.customAction that interpolates between samples
            // anyway, so finer sampling only mattered when the parabola
            // was steep. At 88 m/s launch speed and 18-50m distances the
            // arc is shallow enough that 48 samples is visually identical
            // to 96. Halving it cuts the per-shot allocation in half.
            let traj = BulletPhysics.trajectory(
                aimOffset: shot.aimOffset,
                chosenHoldoverYards: shot.chosenHoldoverYards,
                targetDistanceMeters: shot.station.distanceMeters,
                wind: shot.station.wind,
                samples: 48
            )
            let physicalFlight = shot.station.distanceMeters / BulletPhysics.muzzleVelocity
            let flightDuration = physicalFlight * 1.8
            let followCam = shot.score >= 8
            if followCam { inFollowCam = true }
            // Cinematic shots get an onImpact callback that fires the
            // impact SFX (thwack / glass / miss) at the exact moment the
            // bullet arrives — instead of waiting for the customAction's
            // 1.5 s HOLD + RETURN phases to finish. Non-cinematic shots
            // pass nil so the caller's onShotLanded handles the SFX at
            // score-popup time (player can't perceptually distinguish
            // landing-vs-popup at long range without the close-up view).
            let impactSFX = self.onImpactSFX
            let impactCallback: (() -> Void)? = followCam ? {
                impactSFX?(shot.score, shot.station.target)
            } : nil
            scene.loose(
                trajectory: traj,
                duration: flightDuration,
                followCam: followCam,
                targetWasHit: shot.score > 0,
                onImpact: impactCallback
            ) { [weak self] in
                self?.inFollowCam = false
                onLanded()
            }
        }

        /// Cinematic playback of the opponent's previous shot at this
        /// station. Used at the start of the local player's turn so they
        /// can see how their challenger played the same target —
        /// trajectory, hit point, and resulting decal/shatter — before
        /// they take their own shot.
        ///
        /// The replay borrows the same `scene.loose` machinery as a
        /// regular shot, with three differences:
        ///   1. tracer + bullet-hole colour swap to the opponent's
        ///      `BulletTrailColor` so the resulting decal reads as
        ///      "their shot" on the target face;
        ///   2. always followCam so the user gets the full close-up
        ///      cinematic regardless of the replayed score;
        ///   3. `onImpact` is nil — replay impact sounds would conflict
        ///      with the upcoming live shot's audio and read as confusing.
        ///
        /// After the replay finishes we call `reloadNextShot()` to reset
        /// the rifle rig + restore a fresh bottle face when the replay
        /// shattered the previous one. The tracer colour is restored to
        /// the active shooter's colour by invalidating
        /// `lastAppliedTrailColorRaw` so the next `update()` push
        /// re-applies it.
        func replayOpponentShot(_ shot: Shot,
                                opponentTrailColorRaw: String,
                                currentStation: ShotStation,
                                onReleaseSFX: (() -> Void)?,
                                onImpactSFX: ((Int, TargetKind) -> Void)?,
                                onDone: @escaping () -> Void) {
            let traj = BulletPhysics.trajectory(
                aimOffset: shot.aimOffset,
                chosenHoldoverYards: shot.chosenHoldoverYards,
                targetDistanceMeters: shot.station.distanceMeters,
                wind: shot.station.wind,
                samples: 48
            )
            let physicalFlight = shot.station.distanceMeters / BulletPhysics.muzzleVelocity
            let flightDuration = physicalFlight * 1.8

            // Mark the replay state BEFORE swapping stations so the
            // SwiftUI updateUIView gate skips the
            // `engine.station != coordinator.station` check that would
            // otherwise snap the scene right back to the current
            // station's distance/target.
            isReplaying = true
            inFollowCam = true

            // **Temporary station swap.** The opponent's shot may have
            // been at a different station (different distance,
            // different target kind, different wind) than the current
            // one — most commonly when this player is the FIRST
            // shooter at the new shot index. We push the scene to the
            // replay station so the cinematic plays at the right
            // distance + target, then restore the current station
            // before the live shot.
            let stationChanged = (shot.station != currentStation)
            if stationChanged {
                scene.updateForStation(shot.station)
                station = shot.station
            }

            // Capture the active shooter's colour so we can restore
            // the scene's tracer + bullet-hole tint after the replay.
            // We DON'T invalidate `lastAppliedTrailColorRaw` — that
            // would cause the SwiftUI-driven update() to keep pushing
            // the active colour mid-replay and clobber the opponent
            // tint.
            let activeColorRaw = lastAppliedTrailColorRaw
            let oppColor = BulletTrailColor(rawValue: opponentTrailColorRaw) ?? .amber
            scene.setTrailColor(oppColor)

            // Replay SFX — rifle release at trigger break, impact
            // sound at landing. Mirrors the live-shot audio flow so
            // the cinematic actually sounds like a shot. Earlier
            // builds played the replay silent which read as broken.
            onReleaseSFX?()
            let impactSFX = onImpactSFX
            let shotScore = shot.score
            let shotTarget = shot.station.target
            let impactCallback: (() -> Void)? = {
                impactSFX?(shotScore, shotTarget)
            }

            scene.loose(
                trajectory: traj,
                duration: flightDuration,
                followCam: true,
                targetWasHit: shot.score > 0,
                onImpact: impactCallback
            ) { [weak self] in
                guard let self = self else { onDone(); return }
                self.inFollowCam = false
                // Restore the active shooter's tracer + decal colour
                // before clearing the next-shot rig so the live shot
                // that follows is stamped in their hue, not the
                // opponent's.
                if let activeColor = BulletTrailColor(rawValue: activeColorRaw) {
                    self.scene.setTrailColor(activeColor)
                }
                // Restore the live-turn station BEFORE clearing
                // `isReplaying` so the SwiftUI updateUIView's
                // station-swap gate sees the current station back in
                // place and skips the second redundant call.
                if stationChanged {
                    self.scene.updateForStation(currentStation)
                    self.station = currentStation
                }
                // Reset rifle rig + rebuild a fresh face if the
                // replay shattered a bottle. The opponent's bullet-
                // hole decal stays parented to the target face as a
                // visible hint of where they hit.
                self.scene.reloadNextShot()
                self.isReplaying = false
                onDone()
            }
        }
    }
}

/// SCNView with the 3D scene kept out of the accessibility tree.
///
/// SceneKit's accessibility support exposes EVERY SCNNode (thousands here:
/// grass, trees, ridgelines) as an element, and each element's frame is a
/// `projectPoint` that takes the scene lock the render thread holds for a
/// whole frame. An accessibility walk of the range (VoiceOver, Switch
/// Control, an XCUITest query) therefore queued main behind thousands of
/// frames — the app froze for minutes mid-shot. The nodes mean nothing to
/// assistive tech; the HUD, aim prompt and overlays are the accessible
/// surface. (`accessibilityElementsHidden` alone isn't honoured by the
/// SceneKit element provider, so the children are cut off here.)
final class RangeSCNView: SCNView {
    override var accessibilityElementsHidden: Bool {
        get { true }
        set { }
    }
    override var accessibilityElements: [Any]? {
        get { [] }
        set { }
    }
    override func accessibilityElementCount() -> Int { 0 }
    override func accessibilityElement(at index: Int) -> Any? { nil }
}

// MARK: - Time-sliced scene teardown

/// Tears a finished SceneKit scene down a few milliseconds per frame instead
/// of all at once.
///
/// Handing the scene to a background queue (the previous approach) kept the
/// node `deinit`s off main, but `uiView.scene = nil` and the SCNView's own
/// dealloc still freed the renderer's per-node resources (geometry, textures,
/// Metal buffers) synchronously on main — the 5–15 s freeze at round end.
/// Here we park the view and scene, pause rendering, then remove the node
/// tree leaf-first under a small per-frame time budget so the results screen
/// stays responsive, and only drop the (now empty) scene and view at the end.
private enum SceneGraveyard {
    private final class Job {
        let view: SCNView
        let scenes: [SCNScene]
        var stack: [SCNNode]
        let start = CACurrentMediaTime()
        var slices = 0
        var removed = 0
        var maxSliceMs = 0.0

        init(view: SCNView, scenes: [SCNScene]) {
            self.view = view
            self.scenes = scenes
            self.stack = scenes.flatMap { $0.rootNode.childNodes }
        }
    }

    private static var jobs: [Job] = []
    private static var driving = false
    private static let sliceBudget: CFTimeInterval = 0.003
    private static let sliceInterval: TimeInterval = 1.0 / 60.0
    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "app", category: "SceneGraveyard")

    /// Main thread only.
    static func bury(view: SCNView, scenes: [SCNScene]) {
        view.isPlaying = false
        view.rendersContinuously = false
        view.delegate = nil
        view.isHidden = true
        var seen = Set<ObjectIdentifier>()
        let unique = scenes.filter { seen.insert(ObjectIdentifier($0)).inserted }
        for scene in unique { scene.isPaused = true }
        jobs.append(Job(view: view, scenes: unique))
        guard !driving else { return }
        driving = true
        DispatchQueue.main.async { step() }
    }

    private static func step() {
        guard let job = jobs.first else {
            driving = false
            return
        }
        let sliceStart = CACurrentMediaTime()
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        while CACurrentMediaTime() - sliceStart < sliceBudget, let node = job.stack.last {
            autoreleasepool {
                if node.childNodes.isEmpty {
                    job.stack.removeLast()
                    node.removeFromParentNode()
                    job.removed += 1
                } else {
                    job.stack.append(contentsOf: node.childNodes)
                }
            }
        }
        SCNTransaction.commit()
        job.slices += 1
        job.maxSliceMs = max(job.maxSliceMs, (CACurrentMediaTime() - sliceStart) * 1000)

        if job.stack.isEmpty {
            job.view.scene = nil
            jobs.removeFirst()
            log.info("scene teardown: \(job.removed) nodes, \(job.slices) slices, worst slice \(job.maxSliceMs, format: .fixed(precision: 1)) ms, total \((CACurrentMediaTime() - job.start) * 1000, format: .fixed(precision: 0)) ms")
            // Release the empty scene and the view on separate ticks so
            // neither dealloc lands inside a slice.
            DispatchQueue.main.asyncAfter(deadline: .now() + sliceInterval) { _ = job.view; _ = job.scenes }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + sliceInterval) { step() }
    }
}
