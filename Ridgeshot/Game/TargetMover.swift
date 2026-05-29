import SceneKit
import RidgeshotCore

/// Walking + grazing motion for animal targets.
///
/// Applied to the target's *face* node — a child of the scene's
/// `targetNode`. The face wanders inside the local target-plane frame
/// while `targetNode` itself stays pinned at the station's bullseye.
///
/// Range is intentionally tight (±0.4 m sideways, ±0.04 m gait bob) so:
///   * The visual reads as "this animal is alive" at scope distance,
///   * BulletPhysics + Scoring stay correct without updates — a player
///     who tracks the animal and breaks a clean shot still lands inside
///     the body / kill zone for any reasonable hit-zone diameter.
///
/// Per-species speed:
///   * Whitetail — quick, frequent pauses
///   * Elk       — slow, deliberate gait
///   * Turkey    — short, twitchy steps
///   * Boar      — steady trot
enum TargetMover {

    /// Apply procedurally-driven walking + bob actions to an animal
    /// target face. Olympic targets are no-ops.
    static func applyWalk(to face: SCNNode, kind: TargetKind) {
        guard kind.isAnimal else { return }

        let speedFactor: Double
        let pauseRange: ClosedRange<Double>
        switch kind {
        case .foamWhitetail: speedFactor = 1.0; pauseRange = 0.6...1.4
        case .foamElk:       speedFactor = 0.6; pauseRange = 0.8...2.0
        case .foamTurkey:    speedFactor = 1.4; pauseRange = 0.3...0.7
        case .foamBoar:      speedFactor = 0.9; pauseRange = 0.5...1.0
        default:             return
        }

        // ── Lateral wander ──
        // Three-leg loop: right swing → pause → left swing (double-distance
        // to cross center) → pause → recenter. The animal traces back and
        // forth across the bullseye over ~14 seconds at whitetail speed.
        let sweep: CGFloat = 0.40
        let halfDuration = 3.5 / speedFactor

        let right = SCNAction.moveBy(x:  sweep,     y: 0, z: 0, duration: halfDuration)
        right.timingMode = .easeInEaseOut
        let left  = SCNAction.moveBy(x: -sweep * 2, y: 0, z: 0, duration: halfDuration * 2)
        left.timingMode = .easeInEaseOut
        let back  = SCNAction.moveBy(x:  sweep,     y: 0, z: 0, duration: halfDuration)
        back.timingMode = .easeInEaseOut

        let pauseA = SCNAction.wait(duration: Double.random(in: pauseRange))
        let pauseB = SCNAction.wait(duration: Double.random(in: pauseRange))
        let pauseC = SCNAction.wait(duration: Double.random(in: pauseRange))

        let walkLoop = SCNAction.repeatForever(.sequence([right, pauseA, left, pauseB, back, pauseC]))
        face.runAction(walkLoop, forKey: "walk")

        // ── Gait bob ──
        // Subtle vertical oscillation on its own cycle, decoupled from the
        // sweep so the motion doesn't read as perfectly periodic.
        let bobAmplitude: CGFloat = 0.035
        let bobDuration = 0.55 / speedFactor
        let bobUp = SCNAction.moveBy(x: 0, y:  bobAmplitude, z: 0, duration: bobDuration)
        bobUp.timingMode = .easeInEaseOut
        let bobDown = SCNAction.moveBy(x: 0, y: -bobAmplitude, z: 0, duration: bobDuration)
        bobDown.timingMode = .easeInEaseOut
        let bobLoop = SCNAction.repeatForever(.sequence([bobUp, bobDown]))
        face.runAction(bobLoop, forKey: "bob")
    }

    /// Remove walk + bob from an animal face and snap it back to its
    /// station-local origin. Useful when the target kind switches or the
    /// scene is being torn down.
    static func stopWalk(on face: SCNNode) {
        face.removeAction(forKey: "walk")
        face.removeAction(forKey: "bob")
        face.position = SCNVector3(0, 0, 0)
    }
}
