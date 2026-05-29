import SwiftUI
import SceneKit
import simd
import RidgeshotCore

/// Wraps the SceneKit ArcheryScene as a SwiftUI view and observes the engine
/// directly so every @Published change (drawProgress, sway, aim, stage) propagates
/// into updateUIView and the SceneKit-side per-frame state stays in sync.
struct ArcherySceneView: UIViewRepresentable {

    @ObservedObject var engine: ShotEngine
    let fireTrigger: Bool
    let shot: Shot?
    let resetNonce: Int          // bump to ask the scene to reload the next arrow
    let shooterRifleColorHex: String   // hex colour of the currently shooting player's bow
    let onArrowLanded: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(station: engine.station, onArrowLanded: onArrowLanded)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.scene
        view.allowsCameraControl = false
        view.backgroundColor = .black
        view.rendersContinuously = true
        // Cap the SCN render to 60 fps. iPhone 17 Pro Max defaults to
        // ProMotion (120 Hz), which doubled the GPU work for a game whose
        // animation looks identical at 60 fps (low-poly art, slow arc
        // animations). Cap = half the per-frame GPU cost.
        view.preferredFramesPerSecond = 60
        // MSAA 4X was the dominant GPU cost on a fragment-heavy scene
        // (mountain rings + tree canopies fill most of the screen). The
        // low-poly art doesn't have hard silhouette aliasing problems that
        // 4X buys you over 2X. Drop to 2X = ~half the MSAA resolve cost.
        view.antialiasingMode = .multisampling2X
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
        // animal composite, bow rig, fog, lights). Releasing all that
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
        // ArcheryScene was freezing the device because of trees/grass/mountain
        // allocation cost. Theme/timeOfDay/weather are locked at build time —
        // DeterministicRange picks one per match so the data matches.
        if context.coordinator.needsStationUpdate(for: engine.station) {
            context.coordinator.applyStationUpdate(for: engine.station)
        }

        // Pull live state from the engine — @ObservedObject guarantees this view
        // re-renders on every @Published change.
        context.coordinator.update(
            stage: engine.stage,
            sightOffset: engine.sightOffset,
            aimAdjust: engine.aimAdjust,
            resetNonce: resetNonce,
            rifleColorHex: shooterRifleColorHex
        )
        if fireTrigger, let shot = shot, !context.coordinator.didFire {
            context.coordinator.didFire = true
            context.coordinator.fire(shot: shot, onLanded: onArrowLanded)
        }
        if !fireTrigger {
            context.coordinator.didFire = false
        }
    }

    final class Coordinator {
        /// Optional so we can hand the scene off to a bg queue on teardown
        /// without paying for a synchronous replacement scene init on the
        /// main thread (which was the original "10-second freeze" cost —
        /// the SCN scene's recursive node/geometry/material deinit was
        /// blocking SwiftUI's view-swap commit).
        var scene: ArcheryScene!
        var didFire = false
        var inFollowCam = false
        private var station: ShotStation
        private let onArrowLanded: () -> Void
        private var lastStage: DrawStage = .idle
        private var lastResetNonce: Int = 0
        // Cache the last-applied SCN values so update() can early-out when
        // SwiftUI fires updateUIView for an unrelated @Published change.
        // Without this, every sightOffset tick (60Hz from DisplayLink) was
        // calling setCameraFOV + setDrawProgress + an SCNTransaction even
        // when FOV/draw were constant (e.g. while at full draw, both are
        // pinned at their max values but we were still committing
        // transactions every frame).
        private var lastAppliedFOV: CGFloat = -1
        private var lastAppliedDrawProgress: CGFloat = -1
        private var lastAppliedRifleColorHex: String = ""

        init(station: ShotStation, onArrowLanded: @escaping () -> Void) {
            self.station = station
            self.scene = ArcheryScene(station: station)
            self.onArrowLanded = onArrowLanded
            // Capture the non-optional scene reference now (self.scene is
            // typed `ArcheryScene!` so we have to forcibly unwrap for the
            // bg closure capture — it can't be nil at this point because
            // we just assigned it the line above).
            let scene: ArcheryScene = self.scene
            DispatchQueue.main.async {
                scene.decorate()
            }
        }

        /// Hand the SCN scene off to a background queue so the deep node-tree
        /// release happens off-main. Called from dismantleUIView.
        ///
        /// SwiftUI drops the Coordinator strongly right after dismantleUIView,
        /// which used to trigger the SCNScene's recursive deinit cascade
        /// (400+ nodes, hundreds of geometries/materials) synchronously on
        /// the main thread — the dominant cost in the Results→Menu /
        /// Results→Rematch button-tap freeze.
        ///
        /// Here we capture the scene refs in a bg-queue closure so the last
        /// strong reference drops off-main. The Coordinator's own `scene`
        /// property is niled so its deinit on main has nothing to release.
        func releaseSceneOffMain(uiView: SCNView) {
            let oldUIScene = uiView.scene
            uiView.scene = nil
            let oldOwnedScene = self.scene
            self.scene = nil
            DispatchQueue.global(qos: .utility).async {
                _ = oldUIScene
                _ = oldOwnedScene
            }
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

        func update(stage: DrawStage, sightOffset: SIMD2<Double>, aimAdjust: SIMD2<Double>, resetNonce: Int, rifleColorHex: String) {
            handleStageTransition(from: lastStage, to: stage)
            lastStage = stage

            if resetNonce != lastResetNonce {
                lastResetNonce = resetNonce
                scene.reloadNextArrow()
                // Player switched — recolour the bow ONLY when the hex
                // actually changed. setRifleColor walks the rig and recreates
                // materials, so we don't want to do that every reset if it's
                // the same player picking up another arrow.
                if rifleColorHex != lastAppliedRifleColorHex {
                    scene.setRifleColor(UIColor(hex: rifleColorHex))
                    lastAppliedRifleColorHex = rifleColorHex
                }
            }

            // Camera/rig updates are skipped during the follow-cam cinematic — the
            // SCNAction drives the camera itself and we'd otherwise fight it every frame.
            if inFollowCam { return }

            // Camera does NOT tilt with sway. The bullseye stays glued to
            // wherever the look(at:) call in ArcheryScene's buildCamera /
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

            // Zoom: FOV crunches from 60° down to 10° at full draw (6× magnification).
            // Matches AimCalibration.fullDrawFOVDegrees so the pin overlay and
            // arrow-landing pixel line up. Tighter zoom is needed at 290 fps
            // because the angular drop between pins is genuinely small (~0.33°
            // per 10yd), so the only way to keep pins visually distinguishable
            // on a phone is to magnify the whole sight picture.
            let drawProgress: CGFloat
            let targetFOV: CGFloat
            switch stage {
            case .idle, .released:
                drawProgress = 0; targetFOV = 60
            case .drawing(let p):
                drawProgress = CGFloat(p); targetFOV = 60 - CGFloat(p) * 50
            case .fullDraw, .overdraw:
                drawProgress = 1; targetFOV = 10
            }
            // Only push into SCN when the value actually moved. The drawing
            // case still updates every tick (progress is continuously
            // changing), but .fullDraw / .overdraw / .idle now early-out
            // entirely — saving an SCNTransaction commit per frame in the
            // dominant gameplay state (holding at full draw waiting to
            // release).
            if drawProgress != lastAppliedDrawProgress {
                scene.setDrawProgress(drawProgress)
                lastAppliedDrawProgress = drawProgress
            }
            if targetFOV != lastAppliedFOV {
                scene.setCameraFOV(targetFOV)
                lastAppliedFOV = targetFOV
            }
        }

        private func handleStageTransition(from old: DrawStage, to new: DrawStage) {
            // If a new shot starts, clear any leaked follow-cam state.
            if case .drawing = new {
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
            scene.loose(trajectory: traj, duration: flightDuration, followCam: followCam) { [weak self] in
                self?.inFollowCam = false
                // Bottle blasting: burst the shards on impact, before the
                // UI advances to the next station. The scene method is a
                // no-op for non-bottle targets.
                if shot.score > 0 {
                    self?.scene?.shatterTargetIfBottle()
                }
                onLanded()
            }
        }
    }
}
