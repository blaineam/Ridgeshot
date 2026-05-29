import SceneKit
import UIKit
import simd
import RidgeshotCore

/// First-person low-poly compound bow rig.
///
/// HIDDEN BETWEEN SHOTS — the rig is completely invisible at drawProgress=0
/// so the player gets a clean view of the range between arrows. The bow
/// fades in over the first 15% of the draw, simulating "raising the bow"
/// from a relaxed hold. This matches the UX of modern archery games where
/// the equipment only appears when the player engages with the draw.
///
/// Compound silhouette (when visible):
///   * Tall riser with an hourglass cutout pattern (NOT just a rectangle —
///     the original geometry read as "a stack of bars" because the riser
///     was a featureless 4.4mm rectangle)
///   * Short, stocky LIMBS angled forward (compound bows have short limbs,
///     not the long sweeping limbs of a recurve)
///   * Large eccentric CAMS at the limb tips
///   * Twin cables crossing the riser plane
///   * Single bowstring running cam → nock → cam
///   * Arrow nocked on the string, pointing forward
///   * Grip wrap + hand
///
/// All materials are flat-shaded Lambert with palette colors.
final class FirstPersonRig {

    let root = SCNNode()

    private let bowGroup = SCNNode()
    private let stringNode = SCNNode()
    private let nockedArrow = SCNNode()
    private let drawHand = SCNNode()
    private let bowHand = SCNNode()
    private let stringMid = SCNNode()
    private let palette: Palette

    /// Idle: bow is HIDDEN. We still keep an idle transform for the lerp
    /// math (the bow needs a "from" pose so the draw lerp has somewhere to
    /// start), but at p=0 opacity is 0 so nothing renders.
    private let idleTransform = SCNVector3(0.18, -0.28, -0.50)
    private let idleRotation = SCNVector3(0.06, -0.18, 0.02)
    /// Draw pose — the bow's final position at full draw. Riser is pushed
    /// down-and-left so the centre of the screen (where the SwiftUI peep
    /// ring sits) is clear and the sight picture is unobstructed.
    ///   - x = -0.10: shifts the riser 10cm left of centre, fully outside
    ///     the 10° FOV visible cone (half-width 0.024 at z=-0.28)
    ///   - y = -0.10: drops the riser below screen centre so the cams +
    ///     arrow rest in the lower-left of the frame
    private let drawTransform = SCNVector3(-0.10, -0.10, -0.28)
    private let drawRotation = SCNVector3(0.0, 0.0, 0.0)

    init(palette: Palette) {
        self.palette = palette
        buildBow()
        buildArrow()
        buildHands()
        setDrawProgress(0)
        startBreathing()
    }

    // MARK: - Public API

    private var currentDrawProgress: CGFloat = 0
    private var topLimbBend: SCNNode?
    private var bottomLimbBend: SCNNode?
    /// Materials whose diffuse colour gets replaced when the active player's bow colour
    /// changes (riser + limbs only — string, cams, grip stay constant).
    private var customColorMaterials: [SCNMaterial] = []

    /// Recolour the riser + limbs to the active player's preferred colour.
    func setBowColor(_ color: UIColor) {
        for mat in customColorMaterials {
            mat.diffuse.contents = color
        }
    }

    func setDrawProgress(_ progress: CGFloat) {
        let p = max(0, min(1, progress))
        currentDrawProgress = p

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        SCNTransaction.disableActions = true

        // Whole rig fades in over the first 15% of the draw. At p=0 the bow
        // is COMPLETELY HIDDEN — the player sees a clean range. As the draw
        // begins the bow comes up into shooting position. At p>=0.15 it's
        // fully visible and lerps to the draw pose.
        //
        // Using opacity (not isHidden) so the fade is smooth — isHidden
        // would pop the bow into existence on the first tick of draw.
        let fadeIn: CGFloat = 0.15
        let visibility = p < 0.001 ? 0 : min(1, p / fadeIn)
        root.opacity = visibility
        // Still set isHidden when fully invisible so SceneKit can skip the
        // bow's render pass entirely — saves a fragment shader run on the
        // bow geometry between shots when the player is just looking at
        // the range.
        root.isHidden = visibility < 0.001

        // String pulls back.
        stringMid.position = SCNVector3(0, 0, Float(p) * 0.22)

        // Limbs flex (a tiny rotation at the limb mount).
        let bend = Float(p) * 0.08
        topLimbBend?.eulerAngles.x = -bend
        bottomLimbBend?.eulerAngles.x = bend

        // Bow lerps from idle to draw posture.
        let pos = lerpVec(idleTransform, drawTransform, t: Float(p))
        let rot = lerpVec(idleRotation, drawRotation, t: Float(p))
        root.position = pos
        root.eulerAngles = rot

        // Draw hand fades in slightly later than the bow body.
        drawHand.isHidden = p < 0.10
        drawHand.opacity = CGFloat(max(0, p - 0.10) / 0.90)

        SCNTransaction.commit()
    }

    func loose() {
        nockedArrow.isHidden = true
        let snap = SCNAction.move(to: SCNVector3(0, 0, -0.03), duration: 0.04)
        snap.timingMode = .easeOut
        let rebound = SCNAction.move(to: SCNVector3(0, 0, 0.015), duration: 0.10)
        let settle = SCNAction.move(to: SCNVector3(0, 0, 0), duration: 0.18)
        stringMid.runAction(.sequence([snap, rebound, settle]))

        let recoil = SCNAction.rotateBy(x: -0.06, y: 0, z: 0, duration: 0.08)
        recoil.timingMode = .easeOut
        let recover = SCNAction.rotateBy(x: 0.06, y: 0, z: 0, duration: 0.30)
        recover.timingMode = .easeInEaseOut
        bowGroup.runAction(.sequence([recoil, recover]))

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.18
        drawHand.opacity = 0
        SCNTransaction.commit()
    }

    func resetForNextArrow() {
        nockedArrow.isHidden = false
        currentDrawProgress = 0
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.25
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        setDrawProgress(0)
        SCNTransaction.commit()
    }

    // MARK: - Geometry

    private func buildBow() {
        root.addChildNode(bowGroup)

        let riserMat = MaterialMaker.lambert(color: palette.bowRiser)
        let gripMat = MaterialMaker.lambert(color: palette.bowGrip)
        let camMat = MaterialMaker.lambert(color: palette.bowCam)
        // The riser material is the one we'll recolour per-player. Both the riser
        // shape and the limbs share it, so a single update tints the whole bow body.
        customColorMaterials = [riserMat]
        let stringMat = MaterialMaker.constant(color: UIColor(white: 0.92, alpha: 1))

        // ── RISER ──
        // Real compound risers have an unmistakable silhouette: wide at top
        // and bottom (where the limbs bolt on), narrow in the middle (where
        // your hand wraps the grip), with a window cutout for the arrow.
        // Previous implementation was a 4.4mm-wide RECTANGLE, which rendered
        // as three indistinct vertical bars from any angle that wasn't dead
        // perpendicular — the user's "looks nothing like a compound bow"
        // complaint.
        //
        // This silhouette is an hourglass with curved sides + flared limb
        // pockets at top and bottom. Extruded along z so it has visible
        // thickness.
        let riserPath = UIBezierPath()
        // Start at lower-left corner of bottom limb pocket
        riserPath.move(to: CGPoint(x: -0.038, y: -0.18))
        // Bottom limb pocket (wider at the bottom edge to fit a limb bolt)
        riserPath.addLine(to: CGPoint(x: -0.038, y: -0.15))
        // Curve inward to the grip neck
        riserPath.addQuadCurve(
            to: CGPoint(x: -0.022, y: -0.06),
            controlPoint: CGPoint(x: -0.030, y: -0.10)
        )
        // Grip neck (narrow waist where hand wraps)
        riserPath.addLine(to: CGPoint(x: -0.022, y: 0.06))
        // Curve back outward to the top limb pocket
        riserPath.addQuadCurve(
            to: CGPoint(x: -0.038, y: 0.15),
            controlPoint: CGPoint(x: -0.030, y: 0.10)
        )
        riserPath.addLine(to: CGPoint(x: -0.038, y: 0.18))
        // Top edge of the riser
        riserPath.addLine(to: CGPoint(x: 0.038, y: 0.18))
        // Top limb pocket
        riserPath.addLine(to: CGPoint(x: 0.038, y: 0.15))
        // Curve in to the front side of the grip neck
        riserPath.addQuadCurve(
            to: CGPoint(x: 0.022, y: 0.06),
            controlPoint: CGPoint(x: 0.030, y: 0.10)
        )
        riserPath.addLine(to: CGPoint(x: 0.022, y: -0.06))
        // Curve back out to the bottom limb pocket
        riserPath.addQuadCurve(
            to: CGPoint(x: 0.038, y: -0.15),
            controlPoint: CGPoint(x: 0.030, y: -0.10)
        )
        riserPath.addLine(to: CGPoint(x: 0.038, y: -0.18))
        riserPath.close()

        let riserShape = SCNShape(path: riserPath, extrusionDepth: 0.040)
        riserShape.chamferRadius = 0.004
        riserShape.materials = [riserMat]
        let riserNode = SCNNode(geometry: riserShape)
        riserNode.castsShadow = false
        bowGroup.addChildNode(riserNode)

        // ── GRIP ──
        // Wraps the narrow middle section of the riser.
        let gripBox = SCNBox(width: 0.052, height: 0.13, length: 0.052, chamferRadius: 0.018)
        gripBox.materials = [gripMat]
        let gripNode = SCNNode(geometry: gripBox)
        gripNode.position = SCNVector3(0, -0.01, 0.008)
        gripNode.castsShadow = false
        bowGroup.addChildNode(gripNode)

        // ── ARROW SHELF ──
        // Small horizontal ledge sticking out the front of the riser, just
        // above the grip — this is where the arrow rests. Distinctive
        // compound-bow visual cue.
        let shelfBox = SCNBox(width: 0.026, height: 0.006, length: 0.038, chamferRadius: 0.001)
        shelfBox.materials = [MaterialMaker.lambert(color: UIColor(white: 0.20, alpha: 1))]
        let shelfNode = SCNNode(geometry: shelfBox)
        shelfNode.position = SCNVector3(0.020, 0.025, 0.022)
        bowGroup.addChildNode(shelfNode)

        // ── LIMBS ──
        // Short, stocky limbs angled forward — compound bows have short
        // limbs (12-15" typical), NOT the long sweeping limbs of a
        // recurve. The previous geometry made limbs 30cm long, which
        // made the bow read like a longbow/recurve.
        let topPivot = SCNNode()
        topPivot.position = SCNVector3(0, 0.18, 0)
        bowGroup.addChildNode(topPivot)
        let topLimbNode = makeLimbNode(material: riserMat, isTop: true)
        topPivot.addChildNode(topLimbNode)
        topLimbBend = topPivot

        let botPivot = SCNNode()
        botPivot.position = SCNVector3(0, -0.18, 0)
        bowGroup.addChildNode(botPivot)
        let botLimbNode = makeLimbNode(material: riserMat, isTop: false)
        botPivot.addChildNode(botLimbNode)
        bottomLimbBend = botPivot

        // ── CAMS ──
        // Large eccentric pulleys at the limb tips. These are the most
        // visually distinctive part of a compound bow — they look like
        // big oval wheels. Render as flat discs (cylinders viewed edge-on)
        // with a darker inner cutout to suggest the cam track.
        for (pivot, sign): (SCNNode, Float) in [(topPivot, 1), (botPivot, -1)] {
            // Outer cam disc — larger than before (radius 0.060 vs 0.052)
            // so the cam silhouette is more obviously cam-shaped.
            let cam = SCNCylinder(radius: 0.060, height: 0.020)
            cam.materials = [camMat]
            let camNode = SCNNode(geometry: cam)
            camNode.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
            // Position at the limb tip, with the forward droop of the limb.
            camNode.position = SCNVector3(0, sign * 0.20, -0.085)
            pivot.addChildNode(camNode)

            // Inner darker ring — suggests the cam's eccentric track that
            // the string wraps around. Render as a thinner disc with a
            // contrasting colour, slightly offset so it sits inside the
            // outer cam face.
            let inner = SCNCylinder(radius: 0.038, height: 0.022)
            inner.materials = [MaterialMaker.lambert(color: UIColor(white: 0.12, alpha: 1))]
            let innerNode = SCNNode(geometry: inner)
            innerNode.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
            innerNode.position = SCNVector3(0, sign * 0.20, -0.085)
            pivot.addChildNode(innerNode)

            // Central axle bolt — bright steel dot at the cam's centre,
            // gives the cam an obvious "this is a pulley" focal point.
            let bolt = SCNCylinder(radius: 0.008, height: 0.024)
            bolt.materials = [MaterialMaker.lambert(color: UIColor(white: 0.85, alpha: 1))]
            let boltNode = SCNNode(geometry: bolt)
            boltNode.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
            boltNode.position = SCNVector3(0, sign * 0.20, -0.085)
            pivot.addChildNode(boltNode)
        }

        // ── BOWSTRING ──
        // Single string from top cam edge → nock point → bottom cam edge.
        // The string is what touches the arrow nock and gets drawn back.
        let topString = makeStringSegment(
            from: SCNVector3(0, 0.38, -0.085),
            to:   SCNVector3(0, 0, 0),
            material: stringMat,
            radius: 0.0018
        )
        topString.name = "string_top"
        stringNode.addChildNode(topString)
        let botString = makeStringSegment(
            from: SCNVector3(0, -0.38, -0.085),
            to:   SCNVector3(0, 0, 0),
            material: stringMat,
            radius: 0.0018
        )
        botString.name = "string_bot"
        stringNode.addChildNode(botString)

        // ── CABLES ──
        // THE defining visual of a compound bow: two cables that run from
        // cam to cam, crossing the riser plane. They sit BEHIND the riser
        // (at z negative relative to the riser) so the riser obscures them
        // in the middle — that obscured-then-revealed crossing is what
        // makes a compound bow read as a compound to the eye.
        let cableMat = MaterialMaker.constant(color: UIColor(white: 0.40, alpha: 1))
        let cableOffsetX: Float = 0.018
        for side: Float in [-1, 1] {
            // Long cable runs cam-to-cam parallel to the string, offset to
            // the side so two cables flank the centerline.
            let cable = makeStringSegment(
                from: SCNVector3(side * cableOffsetX, 0.38, -0.085),
                to:   SCNVector3(side * cableOffsetX, -0.38, -0.085),
                material: cableMat,
                radius: 0.0014
            )
            stringNode.addChildNode(cable)
        }

        bowGroup.addChildNode(stringNode)
        bowGroup.addChildNode(stringMid)
        stringMid.position = SCNVector3(0, 0, 0)
    }

    /// Build one short, stocky compound-bow limb as a flat extruded
    /// SCNShape. Compound limbs are short (typically 12-15" / ~0.30-0.38m)
    /// and angled forward steeply from the riser pocket — that distinctive
    /// "swept forward" silhouette is what differentiates a compound from
    /// a recurve at a glance.
    private func makeLimbNode(material: SCNMaterial, isTop: Bool) -> SCNNode {
        // Limb length cut from 0.30 → 0.20 — shorter limbs read as
        // compound instead of recurve.
        let length: CGFloat = 0.20
        let path = UIBezierPath()
        // Outer side of limb (away from riser centerline)
        path.move(to: CGPoint(x: -0.020, y: 0))
        // Limb narrows toward the cam tip
        path.addQuadCurve(
            to: CGPoint(x: -0.012, y: isTop ? length : -length),
            controlPoint: CGPoint(x: -0.024, y: isTop ? length * 0.50 : -length * 0.50)
        )
        path.addLine(to: CGPoint(x: 0.012, y: isTop ? length : -length))
        path.addQuadCurve(
            to: CGPoint(x: 0.020, y: 0),
            controlPoint: CGPoint(x: 0.024, y: isTop ? length * 0.50 : -length * 0.50)
        )
        path.close()

        let shape = SCNShape(path: path, extrusionDepth: 0.024)
        shape.chamferRadius = 0.003
        shape.materials = [material]
        let node = SCNNode(geometry: shape)
        // Steeper forward droop (-0.45 / +0.45 rad ≈ 26°) so the cam ends
        // up clearly in FRONT of the riser plane — characteristic compound
        // bow profile.
        node.eulerAngles.x = isTop ? -0.45 : 0.45
        node.castsShadow = false
        return node
    }

    /// String/cable cylinder helper. `radius` parameterised so cables can be
    /// thinner than the main bowstring (cables are typically narrower in
    /// real bows — the visual hierarchy reads better with thinner cables).
    private func makeStringSegment(from a: SCNVector3, to b: SCNVector3, material: SCNMaterial, radius: CGFloat = 0.0015) -> SCNNode {
        let dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z
        let length = CGFloat(sqrt(dx * dx + dy * dy + dz * dz))
        let cyl = SCNCylinder(radius: radius, height: length)
        cyl.materials = [material]
        let node = SCNNode(geometry: cyl)
        node.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
        let up = SIMD3<Float>(0, 1, 0)
        let dir = simd_normalize(SIMD3<Float>(dx, dy, dz))
        let dot = simd_dot(up, dir)
        if abs(dot - 1) < 1e-5 {
            // already aligned
        } else if abs(dot + 1) < 1e-5 {
            node.eulerAngles = SCNVector3(Float.pi, 0, 0)
        } else {
            let axis = simd_normalize(simd_cross(up, dir))
            let angle = acos(dot)
            node.rotation = SCNVector4(axis.x, axis.y, axis.z, angle)
        }
        return node
    }

    private func buildArrow() {
        let shaft = SCNCylinder(radius: 0.006, height: 0.72)
        shaft.materials = [MaterialMaker.lambert(color: UIColor(white: 0.85, alpha: 1))]
        let shaftNode = SCNNode(geometry: shaft)
        shaftNode.eulerAngles.x = Float.pi / 2
        nockedArrow.addChildNode(shaftNode)

        let head = SCNCone(topRadius: 0.0, bottomRadius: 0.014, height: 0.05)
        head.materials = [MaterialMaker.lambert(color: UIColor(white: 0.55, alpha: 1))]
        let headNode = SCNNode(geometry: head)
        headNode.position = SCNVector3(0, 0, -0.38)
        headNode.eulerAngles.x = -Float.pi / 2
        nockedArrow.addChildNode(headNode)

        for i in 0..<3 {
            let vane = SCNPlane(width: 0.018, height: 0.06)
            let mat = MaterialMaker.lambert(color: i == 0 ? palette.accent : .white)
            mat.isDoubleSided = true
            vane.materials = [mat]
            let vaneNode = SCNNode(geometry: vane)
            vaneNode.position = SCNVector3(0, 0, 0.30)
            vaneNode.eulerAngles.z = Float(i) * (2 * Float.pi / 3)
            nockedArrow.addChildNode(vaneNode)
        }

        // Arrow rests on the bow shelf — front-of-riser, just above grip.
        nockedArrow.position = SCNVector3(0.030, 0.030, 0.020)
        bowGroup.addChildNode(nockedArrow)
    }

    private func buildHands() {
        let skin = UIColor(red: 0.78, green: 0.62, blue: 0.50, alpha: 1)
        let glove = UIColor(red: 0.18, green: 0.18, blue: 0.22, alpha: 1)

        // Bow hand — wrapped around the grip.
        let bowHandShape = SCNBox(width: 0.055, height: 0.11, length: 0.065, chamferRadius: 0.022)
        bowHandShape.materials = [MaterialMaker.lambert(color: skin)]
        let bowHandNode = SCNNode(geometry: bowHandShape)
        bowHandNode.position = SCNVector3(-0.012, -0.04, 0.005)
        bowHandNode.eulerAngles.z = -0.08
        bowHand.addChildNode(bowHandNode)
        bowGroup.addChildNode(bowHand)

        // Draw hand — gloved, behind the string at full draw.
        let drawHandShape = SCNBox(width: 0.07, height: 0.09, length: 0.06, chamferRadius: 0.02)
        drawHandShape.materials = [MaterialMaker.lambert(color: glove)]
        let drawHandNode = SCNNode(geometry: drawHandShape)
        drawHandNode.position = .init(0, 0, 0)
        drawHand.addChildNode(drawHandNode)
        drawHand.position = SCNVector3(0.05, -0.02, 0.22)
        drawHand.isHidden = true
        bowGroup.addChildNode(drawHand)
    }

    private func lerpVec(_ a: SCNVector3, _ b: SCNVector3, t: Float) -> SCNVector3 {
        SCNVector3(a.x + (b.x - a.x) * t,
                   a.y + (b.y - a.y) * t,
                   a.z + (b.z - a.z) * t)
    }

    private func startBreathing() {
        let up = SCNAction.move(by: SCNVector3(0, 0.012, 0), duration: 1.8)
        up.timingMode = .easeInEaseOut
        let down = SCNAction.move(by: SCNVector3(0, -0.012, 0), duration: 1.8)
        down.timingMode = .easeInEaseOut
        let breathe = SCNAction.repeatForever(.sequence([up, down]))
        bowGroup.runAction(breathe, forKey: "breathing")
    }
}
