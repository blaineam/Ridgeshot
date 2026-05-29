import SceneKit
import RidgeshotCore

/// Walking + grazing motion for animal targets.
///
/// Applied to the target's *face* node — a child of the scene's
/// `targetNode`. The face wanders inside the local target-plane frame
/// while `targetNode` itself stays pinned at the station's bullseye.
///
/// Three concurrent layers:
///   * Lateral wander — slow ±0.4 m sideways traversal across the
///     bullseye so the animal reads as actively moving in the lane.
///   * Gait bob — subtle vertical oscillation coupled to the walk
///     cadence.
///   * Leg-swing gait — four hip pivots (named `leg.FN/FF/BN/BF` in
///     deerNode) are rotated around the Z axis in a four-beat lateral
///     walk pattern: RH → RF → LH → LF, each phase-offset by ¼ cycle.
///
/// Lateral range is intentionally tight (±0.4 m) so BulletPhysics +
/// Scoring stay correct without further updates — a player who tracks
/// the animal and breaks a clean shot still lands inside the body /
/// kill zone for any reasonable hit-zone diameter.
enum TargetMover {

    /// Apply procedurally-driven walking + bob + leg-swing actions to
    /// an animal target face. Olympic / steel / bottle targets are
    /// no-ops.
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
        let bobAmplitude: CGFloat = 0.035
        let bobDuration = 0.55 / speedFactor
        let bobUp = SCNAction.moveBy(x: 0, y:  bobAmplitude, z: 0, duration: bobDuration)
        bobUp.timingMode = .easeInEaseOut
        let bobDown = SCNAction.moveBy(x: 0, y: -bobAmplitude, z: 0, duration: bobDuration)
        bobDown.timingMode = .easeInEaseOut
        let bobLoop = SCNAction.repeatForever(.sequence([bobUp, bobDown]))
        face.runAction(bobLoop, forKey: "bob")

        // ── Leg-swing gait ──
        // Four-beat lateral walk. Each hip rotates around Z (the axis
        // pointing right in the deer's local frame, perpendicular to the
        // walking direction), so the leg swings forward → back through
        // the XY plane. Phase order is right-hind, right-fore, left-hind,
        // left-fore at ¼-cycle intervals.
        let cycle = 2.6 / speedFactor
        let swingRange: CGFloat = 0.30   // radians on each side of neutral
        let phasePattern: [(name: String, fraction: Double)] = [
            ("leg.BN", 0.00),
            ("leg.FN", 0.25),
            ("leg.BF", 0.50),
            ("leg.FF", 0.75)
        ]
        for (name, frac) in phasePattern {
            guard let hip = face.childNode(withName: name, recursively: true) else { continue }
            // Centre the oscillation around neutral by starting the leg at
            // its backward extreme.
            hip.eulerAngles.z = -Float(swingRange)
            let forward = SCNAction.rotateBy(x: 0, y: 0, z: swingRange * 2, duration: cycle / 2)
            forward.timingMode = .easeInEaseOut
            let backward = SCNAction.rotateBy(x: 0, y: 0, z: -swingRange * 2, duration: cycle / 2)
            backward.timingMode = .easeInEaseOut
            let loop = SCNAction.repeatForever(.sequence([forward, backward]))
            let action = SCNAction.sequence([
                SCNAction.wait(duration: cycle * frac),
                loop
            ])
            hip.runAction(action, forKey: "gait")
        }
    }

    /// Remove walk + bob + per-leg gait from an animal face and snap it
    /// back to its station-local origin.
    static func stopWalk(on face: SCNNode) {
        face.removeAction(forKey: "walk")
        face.removeAction(forKey: "bob")
        for legId in ["leg.FN", "leg.FF", "leg.BN", "leg.BF"] {
            if let hip = face.childNode(withName: legId, recursively: true) {
                hip.removeAction(forKey: "gait")
                hip.eulerAngles = SCNVector3Zero
            }
        }
        face.position = SCNVector3(0, 0, 0)
    }
}
