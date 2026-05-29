import SceneKit
import UIKit
import simd
import RidgeshotCore

/// First-person low-poly bolt-action rifle rig.
///
/// HIDDEN BETWEEN SHOTS — the rig is completely invisible at aimProgress=0
/// so the player gets a clean view of the range between shots. The rifle
/// fades in over the first 15% of the prep, simulating "shouldering the
/// rifle" from a low-ready hold. This matches the UX of modern marksman
/// games where the weapon only appears when the player engages with the
/// shot cycle.
///
/// Bolt-action silhouette (when visible):
///   * Wood STOCK with cheekpiece, pistol grip neck, and recoil pad
///   * FOREND (handguard) forward of receiver
///   * Steel RECEIVER block with bolt body + RIGHT-side bolt handle
///   * Long BARREL extending forward + small muzzle brake
///   * SCOPE: tube + objective bell (front) + ocular (rear) + glass disc
///   * Two scope-ring mounts clamping tube to receiver
///   * TRIGGER GUARD loop + small trigger + box MAGAZINE under receiver
///   * Trigger hand wrapping pistol grip; support hand on the forend
///
/// All materials are flat-shaded Lambert with palette colors.
final class FirstPersonRig {

    let root = SCNNode()

    private let rifleGroup = SCNNode()
    private let boltGroup = SCNNode()       // bolt body + handle; cycles between shots
    private let triggerFinger = SCNNode()   // small finger node on the trigger
    private let triggerHand = SCNNode()
    private let supportHand = SCNNode()
    private let palette: Palette

    /// Idle: rifle is HIDDEN. We still keep an idle transform for the lerp
    /// math (the rifle needs a "from" pose so the shoulder lerp has somewhere
    /// to start), but at p=0 opacity is 0 so nothing renders.
    private let idleTransform = SCNVector3(0.18, -0.30, -0.55)
    private let idleRotation = SCNVector3(0.10, -0.20, -0.05)
    /// Shouldered pose — the rifle's final position at full prep. Scope
    /// tube aligned with screen center, stock pulled against the shoulder.
    ///   - x = -0.06: barrel sits just left-of-center; reticle overlay
    ///     sits at exact center so the scope tube reads as "below" the
    ///     reticle picture (you're looking THROUGH it, not AT it).
    ///   - y = -0.05: drops the receiver below screen center; the scope
    ///     tube + barrel are the only parts in the upper half of the view.
    private let drawTransform = SCNVector3(-0.06, -0.05, -0.22)
    private let drawRotation = SCNVector3(0.0, 0.0, 0.0)

    private var currentDrawProgress: CGFloat = 0
    /// Materials whose diffuse colour gets replaced when the active player's
    /// rifle stock colour changes (wood parts only — steel, scope, barrel,
    /// glass stay constant).
    private var customColorMaterials: [SCNMaterial] = []

    init(palette: Palette) {
        self.palette = palette
        buildRifle()
        buildHands()
        setAimProgress(0)
        startBreathing()
    }

    // MARK: - Public API

    /// Recolour the wood (stock + grip + forend) to the active player's
    /// preferred colour.
    func setRifleColor(_ color: UIColor) {
        for mat in customColorMaterials {
            mat.diffuse.contents = color
        }
    }

    func setAimProgress(_ progress: CGFloat) {
        let p = max(0, min(1, progress))
        currentDrawProgress = p

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        SCNTransaction.disableActions = true

        // Rifle visibility curve — you can't see your own rifle through
        // your own scope, so the rig fades IN during the raise then
        // fades back OUT before the scope picture fully takes over.
        //
        //   p = 0.00      → hidden (clean range view)
        //   p = 0.00→0.15 → fade in (rifle shouldering)
        //   p = 0.15→0.60 → fully visible
        //   p = 0.60→0.85 → fade out (scope picture taking over)
        //   p = 0.85→1.00 → hidden (player is looking THROUGH the scope)
        //
        // Without the trailing fade, the brass objective bell sits in
        // front of the reticle overlay at full zoom and blocks the shot
        // picture — exactly what the player would see if they were
        // holding the rifle but somehow looking at their own muzzle.
        let visibility: CGFloat
        if p < 0.001 {
            visibility = 0
        } else if p < 0.15 {
            visibility = p / 0.15
        } else if p < 0.60 {
            visibility = 1
        } else if p < 0.85 {
            visibility = 1 - (p - 0.60) / 0.25
        } else {
            visibility = 0
        }
        root.opacity = visibility
        // Skip the rifle render pass entirely while invisible — saves a
        // fragment shader run on the geometry between shots and during
        // the scope-picture phase.
        root.isHidden = visibility < 0.001

        // Trigger finger preps as the shooter settles into the shot. The
        // finger creeps from the guard wall onto the trigger face.
        let triggerCreep = Float(p) * 0.004
        triggerFinger.position = SCNVector3(0, 0, -triggerCreep)

        // Rifle lerps from idle to shouldered posture.
        let pos = lerpVec(idleTransform, drawTransform, t: Float(p))
        let rot = lerpVec(idleRotation, drawRotation, t: Float(p))
        root.position = pos
        root.eulerAngles = rot

        // Support hand fades in slightly after the rifle body.
        supportHand.isHidden = p < 0.10
        supportHand.opacity = CGFloat(max(0, p - 0.10) / 0.90)

        SCNTransaction.commit()
    }

    /// Fire the shot: trigger pull + recoil + muzzle rise + recovery.
    /// Called by the scene on shot release.
    func fire() {
        // Trigger snap.
        let pull = SCNAction.move(to: SCNVector3(0, 0, -0.018), duration: 0.025)
        pull.timingMode = .easeOut
        let release = SCNAction.move(to: SCNVector3(0, 0, 0), duration: 0.10)
        triggerFinger.runAction(.sequence([pull, release]))

        // Recoil: rifle group kicks back along z + slight muzzle rise.
        let kick = SCNAction.move(by: SCNVector3(0, 0.006, 0.034), duration: 0.05)
        kick.timingMode = .easeOut
        let muzzleRise = SCNAction.rotateBy(x: -0.05, y: 0, z: 0, duration: 0.05)
        muzzleRise.timingMode = .easeOut
        let kickGroup = SCNAction.group([kick, muzzleRise])
        let recoverPos = SCNAction.move(by: SCNVector3(0, -0.006, -0.034), duration: 0.32)
        recoverPos.timingMode = .easeInEaseOut
        let recoverRot = SCNAction.rotateBy(x: 0.05, y: 0, z: 0, duration: 0.32)
        recoverRot.timingMode = .easeInEaseOut
        let recoverGroup = SCNAction.group([recoverPos, recoverRot])
        rifleGroup.runAction(.sequence([kickGroup, recoverGroup]))
    }

    /// Cycle the bolt and re-settle to idle for the next shot. Classic
    /// four-step bolt-action cycle: lift → pull → push → lock. Then the
    /// whole rig lerps back to the hidden idle pose.
    func resetForNextShot() {
        currentDrawProgress = 0

        let liftBolt = SCNAction.rotateBy(x: -.pi / 2, y: 0, z: 0, duration: 0.12)
        let pullBolt = SCNAction.move(by: SCNVector3(0, 0, 0.030), duration: 0.12)
        let pushBolt = SCNAction.move(by: SCNVector3(0, 0, -0.030), duration: 0.12)
        let lockBolt = SCNAction.rotateBy(x: .pi / 2, y: 0, z: 0, duration: 0.12)
        boltGroup.runAction(.sequence([liftBolt, pullBolt, pushBolt, lockBolt]))

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.30
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        setAimProgress(0)
        SCNTransaction.commit()
    }

    // MARK: - Geometry

    private func buildRifle() {
        root.addChildNode(rifleGroup)

        let stockMat = MaterialMaker.lambert(color: palette.rifleStock)
        let gripMat = MaterialMaker.lambert(color: palette.rifleGrip)
        let steelMat = MaterialMaker.lambert(color: UIColor(white: 0.32, alpha: 1))
        let bluedMat = MaterialMaker.lambert(color: UIColor(white: 0.12, alpha: 1))
        let scopeMat = MaterialMaker.lambert(color: palette.rifleAccent)
        // Stock + grip + forend share so a single update tints the whole
        // wood body when the player's preferred colour changes.
        customColorMaterials = [stockMat, gripMat]

        // ── BUTTSTOCK ──
        // Wood shoulder body; curved comb sloping from heel down to wrist.
        let stockPath = UIBezierPath()
        stockPath.move(to: CGPoint(x: -0.150, y: -0.025))
        stockPath.addLine(to: CGPoint(x: -0.150, y:  0.028))
        stockPath.addQuadCurve(
            to: CGPoint(x: -0.038, y: 0.022),
            controlPoint: CGPoint(x: -0.095, y: 0.032)
        )
        stockPath.addLine(to: CGPoint(x: 0.000, y: -0.006))
        stockPath.addLine(to: CGPoint(x: 0.000, y: -0.030))
        stockPath.addLine(to: CGPoint(x: -0.150, y: -0.025))
        stockPath.close()
        let stockShape = SCNShape(path: stockPath, extrusionDepth: 0.046)
        stockShape.chamferRadius = 0.006
        stockShape.materials = [stockMat]
        let stockNode = SCNNode(geometry: stockShape)
        stockNode.position = SCNVector3(0, 0, -0.023)
        stockNode.castsShadow = false
        rifleGroup.addChildNode(stockNode)

        // ── RECOIL PAD ──
        let pad = SCNBox(width: 0.012, height: 0.052, length: 0.046, chamferRadius: 0.004)
        pad.materials = [MaterialMaker.lambert(color: UIColor(white: 0.04, alpha: 1))]
        let padNode = SCNNode(geometry: pad)
        padNode.position = SCNVector3(-0.156, 0.002, 0)
        rifleGroup.addChildNode(padNode)

        // ── PISTOL GRIP ──
        let gripPath = UIBezierPath()
        gripPath.move(to: CGPoint(x: 0.002, y: -0.006))
        gripPath.addLine(to: CGPoint(x: 0.024, y: -0.006))
        gripPath.addQuadCurve(
            to: CGPoint(x: 0.020, y: -0.072),
            controlPoint: CGPoint(x: 0.042, y: -0.042)
        )
        gripPath.addLine(to: CGPoint(x: -0.014, y: -0.072))
        gripPath.addQuadCurve(
            to: CGPoint(x: 0.002, y: -0.006),
            controlPoint: CGPoint(x: -0.012, y: -0.040)
        )
        gripPath.close()
        let gripShape = SCNShape(path: gripPath, extrusionDepth: 0.042)
        gripShape.chamferRadius = 0.005
        gripShape.materials = [gripMat]
        let gripNode = SCNNode(geometry: gripShape)
        gripNode.position = SCNVector3(0, 0, -0.021)
        gripNode.castsShadow = false
        rifleGroup.addChildNode(gripNode)

        // ── FOREND (handguard forward of receiver) ──
        let forend = SCNBox(width: 0.230, height: 0.042, length: 0.048, chamferRadius: 0.008)
        forend.materials = [stockMat]
        let forendNode = SCNNode(geometry: forend)
        forendNode.position = SCNVector3(0.185, -0.020, 0)
        rifleGroup.addChildNode(forendNode)

        // ── RECEIVER ──
        let receiver = SCNBox(width: 0.115, height: 0.040, length: 0.044, chamferRadius: 0.003)
        receiver.materials = [bluedMat]
        let receiverNode = SCNNode(geometry: receiver)
        receiverNode.position = SCNVector3(0.048, 0.011, 0)
        rifleGroup.addChildNode(receiverNode)

        // ── MAGAZINE (detachable box) ──
        let mag = SCNBox(width: 0.044, height: 0.030, length: 0.036, chamferRadius: 0.003)
        mag.materials = [bluedMat]
        let magNode = SCNNode(geometry: mag)
        magNode.position = SCNVector3(0.050, -0.023, 0)
        rifleGroup.addChildNode(magNode)

        // ── TRIGGER GUARD ──
        let guardPath = UIBezierPath()
        guardPath.move(to: CGPoint(x: 0.020, y: -0.012))
        guardPath.addLine(to: CGPoint(x: 0.020, y: -0.024))
        guardPath.addQuadCurve(
            to: CGPoint(x: 0.054, y: -0.024),
            controlPoint: CGPoint(x: 0.037, y: -0.036)
        )
        guardPath.addLine(to: CGPoint(x: 0.054, y: -0.012))
        guardPath.addLine(to: CGPoint(x: 0.050, y: -0.012))
        guardPath.addLine(to: CGPoint(x: 0.050, y: -0.020))
        guardPath.addQuadCurve(
            to: CGPoint(x: 0.024, y: -0.020),
            controlPoint: CGPoint(x: 0.037, y: -0.030)
        )
        guardPath.addLine(to: CGPoint(x: 0.024, y: -0.012))
        guardPath.close()
        let guardShape = SCNShape(path: guardPath, extrusionDepth: 0.014)
        guardShape.chamferRadius = 0.001
        guardShape.materials = [bluedMat]
        let guardNode = SCNNode(geometry: guardShape)
        guardNode.position = SCNVector3(0, 0, -0.007)
        guardNode.castsShadow = false
        rifleGroup.addChildNode(guardNode)

        // ── TRIGGER ──
        let trigger = SCNBox(width: 0.004, height: 0.014, length: 0.005, chamferRadius: 0.001)
        trigger.materials = [steelMat]
        let triggerNode = SCNNode(geometry: trigger)
        triggerNode.position = SCNVector3(0.036, -0.019, 0)
        triggerFinger.addChildNode(triggerNode)
        rifleGroup.addChildNode(triggerFinger)

        // ── BARREL ──
        let barrelLength: CGFloat = 0.58
        let barrel = SCNCylinder(radius: 0.0090, height: barrelLength)
        barrel.materials = [bluedMat]
        let barrelNode = SCNNode(geometry: barrel)
        barrelNode.eulerAngles.z = .pi / 2
        barrelNode.position = SCNVector3(0.108 + Float(barrelLength) / 2, 0.015, 0)
        rifleGroup.addChildNode(barrelNode)

        // ── MUZZLE BRAKE ──
        let brake = SCNCylinder(radius: 0.0120, height: 0.026)
        brake.materials = [bluedMat]
        let brakeNode = SCNNode(geometry: brake)
        brakeNode.eulerAngles.z = .pi / 2
        brakeNode.position = SCNVector3(0.108 + Float(barrelLength) + 0.013, 0.015, 0)
        rifleGroup.addChildNode(brakeNode)

        // ── SCOPE ──
        // Tube + objective bell + ocular + glass disc + 2 mounting rings.
        let scopeCenterX: Float = 0.078
        let scopeY: Float = 0.046
        let scopeLength: CGFloat = 0.195

        let tube = SCNCylinder(radius: 0.012, height: scopeLength)
        tube.materials = [scopeMat]
        let tubeNode = SCNNode(geometry: tube)
        tubeNode.eulerAngles.z = .pi / 2
        tubeNode.position = SCNVector3(scopeCenterX, scopeY, 0)
        rifleGroup.addChildNode(tubeNode)

        // Objective bell (front; wider than the tube)
        let objective = SCNCylinder(radius: 0.022, height: 0.033)
        objective.materials = [scopeMat]
        let objectiveNode = SCNNode(geometry: objective)
        objectiveNode.eulerAngles.z = .pi / 2
        objectiveNode.position = SCNVector3(scopeCenterX + Float(scopeLength) / 2 + 0.013, scopeY, 0)
        rifleGroup.addChildNode(objectiveNode)

        // Glass disc at the front face of the objective
        let glass = SCNCylinder(radius: 0.020, height: 0.0015)
        glass.materials = [MaterialMaker.lambert(color: UIColor(red: 0.06, green: 0.14, blue: 0.20, alpha: 1))]
        let glassNode = SCNNode(geometry: glass)
        glassNode.eulerAngles.z = .pi / 2
        glassNode.position = SCNVector3(scopeCenterX + Float(scopeLength) / 2 + 0.030, scopeY, 0)
        rifleGroup.addChildNode(glassNode)

        // Ocular (rear; slightly wider)
        let ocular = SCNCylinder(radius: 0.020, height: 0.030)
        ocular.materials = [scopeMat]
        let ocularNode = SCNNode(geometry: ocular)
        ocularNode.eulerAngles.z = .pi / 2
        ocularNode.position = SCNVector3(scopeCenterX - Float(scopeLength) / 2 - 0.013, scopeY, 0)
        rifleGroup.addChildNode(ocularNode)

        // Eye-cup at the back (player side)
        let eyeCup = SCNCylinder(radius: 0.022, height: 0.008)
        eyeCup.materials = [MaterialMaker.lambert(color: .black)]
        let eyeCupNode = SCNNode(geometry: eyeCup)
        eyeCupNode.eulerAngles.z = .pi / 2
        eyeCupNode.position = SCNVector3(scopeCenterX - Float(scopeLength) / 2 - 0.030, scopeY, 0)
        rifleGroup.addChildNode(eyeCupNode)

        // Scope-ring mounts (2 small rings clamping tube to receiver)
        for ringX: Float in [0.040, 0.115] {
            let ring = SCNTorus(ringRadius: 0.013, pipeRadius: 0.0030)
            ring.materials = [steelMat]
            let ringNode = SCNNode(geometry: ring)
            ringNode.eulerAngles.x = .pi / 2
            ringNode.position = SCNVector3(ringX, scopeY, 0)
            rifleGroup.addChildNode(ringNode)
        }

        // ── BOLT BODY + HANDLE ──
        // Bolt sits in the top of the receiver. Bolt handle protrudes
        // RIGHT (positive z) — the classic right-hand bolt position.
        let boltBody = SCNCylinder(radius: 0.009, height: 0.082)
        boltBody.materials = [steelMat]
        let boltBodyNode = SCNNode(geometry: boltBody)
        boltBodyNode.eulerAngles.z = .pi / 2
        boltBodyNode.position = SCNVector3(0.022, 0.027, 0)
        boltGroup.addChildNode(boltBodyNode)

        // Bolt handle shaft — small lever sticking RIGHT from the bolt body.
        let handleShaft = SCNCylinder(radius: 0.003, height: 0.024)
        handleShaft.materials = [steelMat]
        let handleShaftNode = SCNNode(geometry: handleShaft)
        handleShaftNode.eulerAngles.x = .pi / 2
        handleShaftNode.position = SCNVector3(-0.014, 0.027, 0.022)
        boltGroup.addChildNode(handleShaftNode)

        // Bolt handle ball
        let handleBall = SCNSphere(radius: 0.006)
        handleBall.materials = [steelMat]
        let handleBallNode = SCNNode(geometry: handleBall)
        handleBallNode.position = SCNVector3(-0.014, 0.027, 0.035)
        boltGroup.addChildNode(handleBallNode)

        rifleGroup.addChildNode(boltGroup)
    }

    private func buildHands() {
        let skin = UIColor(red: 0.78, green: 0.62, blue: 0.50, alpha: 1)
        let glove = UIColor(red: 0.18, green: 0.18, blue: 0.22, alpha: 1)

        // Trigger hand — wraps the pistol grip behind the trigger guard.
        let triggerHandShape = SCNBox(width: 0.048, height: 0.090, length: 0.060, chamferRadius: 0.022)
        triggerHandShape.materials = [MaterialMaker.lambert(color: skin)]
        let triggerHandNode = SCNNode(geometry: triggerHandShape)
        triggerHandNode.position = SCNVector3(0.012, -0.046, 0.012)
        triggerHandNode.eulerAngles.z = -0.22
        triggerHand.addChildNode(triggerHandNode)
        rifleGroup.addChildNode(triggerHand)

        // Support hand — gloved, gripping the forend forward of the receiver.
        let supportHandShape = SCNBox(width: 0.062, height: 0.078, length: 0.058, chamferRadius: 0.022)
        supportHandShape.materials = [MaterialMaker.lambert(color: glove)]
        let supportHandNode = SCNNode(geometry: supportHandShape)
        supportHandNode.position = .init(0, 0, 0)
        supportHand.addChildNode(supportHandNode)
        supportHand.position = SCNVector3(0.205, -0.062, 0)
        supportHand.isHidden = true
        rifleGroup.addChildNode(supportHand)
    }

    private func lerpVec(_ a: SCNVector3, _ b: SCNVector3, t: Float) -> SCNVector3 {
        SCNVector3(a.x + (b.x - a.x) * t,
                   a.y + (b.y - a.y) * t,
                   a.z + (b.z - a.z) * t)
    }

    private func startBreathing() {
        // Slow marksman breathing cadence: 3.5s up / 3.5s down. Slower than
        // a drawn bow's 1.8s — rifle shooters take longer, more controlled
        // breaths because they're not fighting draw weight.
        let up = SCNAction.move(by: SCNVector3(0, 0.008, 0), duration: 3.5)
        up.timingMode = .easeInEaseOut
        let down = SCNAction.move(by: SCNVector3(0, -0.008, 0), duration: 3.5)
        down.timingMode = .easeInEaseOut
        let breathe = SCNAction.repeatForever(.sequence([up, down]))
        rifleGroup.runAction(breathe, forKey: "breathing")
    }
}
