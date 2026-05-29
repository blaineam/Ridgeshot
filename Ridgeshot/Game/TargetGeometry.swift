import SceneKit
import UIKit
import RidgeshotCore

/// Builds the SceneKit node for a target boss or 3D foam animal.
///
/// Design: every target's LOCAL origin (0,0,0) is the visible scoring centre
/// (Olympic 10-ring centre or the animal's heart kill zone). The body is built
/// AROUND that point — body box, legs, neck, antlers, etc. all positioned
/// relative to the heart. The animal's broadside is along +Z so it faces the
/// camera with no root rotation.
///
/// Because the root origin == the bullseye, parenting this under
/// `MarksmanScene.targetNode` (placed at world (0, bullseyeY, -distance))
/// puts the bullseye exactly at the camera's lookAt target. That means the
/// SwiftUI peep overlay's centre (screen centre) aligns pixel-perfect with
/// the scoring centre, and aim=0 → bullet lands at the bullseye visually.
enum TargetGeometry {

    /// Shared dark "feature" material — used for eyes, nostrils, hoof tips,
    /// turkey beak shadow. One Lambert material reused everywhere to keep
    /// material count low (SceneKit batches by material).
    private static let featureMat: SCNMaterial = MaterialMaker.lambert(
        color: UIColor(white: 0.08, alpha: 1)
    )

    static func node(for kind: TargetKind) -> SCNNode {
        switch kind {
        case .olympic:        return olympicNode()
        case .foamWhitetail:  return deerNode(kind: .foamWhitetail)
        case .foamElk:        return deerNode(kind: .foamElk)
        case .foamTurkey:     return turkeyNode()
        case .foamBoar:       return boarNode()
        case .steelPlate:     return steelPlateNode()
        case .bottleSmall:    return bottleNode(kind: .bottleSmall)
        case .bottleMedium:   return bottleNode(kind: .bottleMedium)
        case .bottleLarge:    return bottleNode(kind: .bottleLarge)
        }
    }

    /// Add one scaled sphere (chest / hindquarter / belly segment) to the
    /// body at the given centre with the given XYZ size in metres. Replaces
    /// the old "single SCNBox body" approach — overlapping scaled spheres
    /// give an organic quadruped silhouette instead of an axis-aligned cube.
    /// segmentCount = 14 is the sweet spot: smooth enough to read as round,
    /// cheap enough to keep the per-animal node count manageable.
    private static func addBodySegment(to root: SCNNode, material: SCNMaterial,
                                       centre: SCNVector3, size: SCNVector3) {
        let sphere = SCNSphere(radius: 0.5)
        sphere.segmentCount = 14
        sphere.materials = [material]
        let node = SCNNode(geometry: sphere)
        node.scale = size            // size is the segment's diameter in XYZ
        node.position = centre
        root.addChildNode(node)
    }

    /// Build a limb (cylinder) that pivots at its BASE, not its centre, so
    /// rotating it tilts only the TIP — the base stays glued to the
    /// attachment point. Returns a parent node positioned at `base`; rotate
    /// the parent's eulerAngles to point the limb in the desired direction.
    ///
    /// Without this helper, antlers/ears that were rotated outward via
    /// X/Z rotation had their bases drift away from the head because
    /// SCNNode rotation pivots around the node's local origin, which for
    /// a centred cylinder is the cylinder's centre — not where you want
    /// to anchor it.
    private static func makeBaseAnchoredLimb(
        radius: CGFloat,
        length: CGFloat,
        material: SCNMaterial,
        base: SCNVector3,
        eulerAngles: SCNVector3
    ) -> SCNNode {
        let pivot = SCNNode()
        pivot.position = base
        pivot.eulerAngles = eulerAngles

        let geometry = SCNCylinder(radius: radius, height: length)
        geometry.materials = [material]
        let geometryNode = SCNNode(geometry: geometry)
        // Cylinder geometry is centred on its node's origin. Offset the
        // geometry node UP by half-length so the cylinder's BASE sits at
        // the pivot's origin. Now rotating the pivot rotates the cylinder
        // around its base.
        geometryNode.position = SCNVector3(0, Float(length / 2), 0)
        pivot.addChildNode(geometryNode)
        return pivot
    }

    /// Two small eyes mounted on either side of the head's front face.
    /// `headCentre` is the head box's centre in target-local coords.
    private static func addEyes(to root: SCNNode, headCentre: SCNVector3,
                                spread: Float, eyeRadius: CGFloat = 0.012) {
        for side: Float in [-1, 1] {
            let eye = SCNSphere(radius: eyeRadius)
            eye.segmentCount = 6
            eye.materials = [featureMat]
            let n = SCNNode(geometry: eye)
            n.position = SCNVector3(
                headCentre.x,
                headCentre.y,
                headCentre.z + side * spread
            )
            root.addChildNode(n)
        }
    }

    /// Triangular boxes angled outward — recognisable as ears at distance
    /// without going off-style. `headTop` is the world-up surface of the
    /// head where the ear's BASE should attach.
    ///
    /// Each ear pivots around its base (not its centre) so the Z-axis
    /// splay tilts only the tip outward; the base stays glued to the head.
    private static func addEars(to root: SCNNode, headTop: SCNVector3,
                                spread: Float, length: CGFloat,
                                material: SCNMaterial) {
        for side: Float in [-1, 1] {
            let ear = SCNBox(width: length * 0.35, height: length, length: 0.018,
                             chamferRadius: 0.01)
            ear.materials = [material]
            // Pivot node sits AT the ear's base on the head's top surface.
            let pivot = SCNNode()
            pivot.position = SCNVector3(
                headTop.x,
                headTop.y,
                headTop.z + side * spread
            )
            pivot.eulerAngles = SCNVector3(0, 0, side * 0.45)
            // Offset the ear geometry UP by half-length so its base sits at
            // the pivot's origin — rotation pivots around the base now.
            let earNode = SCNNode(geometry: ear)
            earNode.position = SCNVector3(0, Float(length) / 2, 0)
            pivot.addChildNode(earNode)
            root.addChildNode(pivot)
        }
    }

    /// Small dark cube at the base of each leg so legs read as having hooves
    /// instead of disappearing into the ground line.
    private static func addHooves(to root: SCNNode, legPositions: [SCNVector3],
                                  groundLocalY: Float) {
        for legPos in legPositions {
            let hoof = SCNBox(width: 0.10, height: 0.06, length: 0.10,
                              chamferRadius: 0.02)
            hoof.materials = [featureMat]
            let n = SCNNode(geometry: hoof)
            n.position = SCNVector3(legPos.x, groundLocalY + 0.03, legPos.z)
            root.addChildNode(n)
        }
    }

    // MARK: - Olympic boss

    private static func olympicNode() -> SCNNode {
        // Square straw bale boss with the paper face on the front. Local
        // origin is the 10-ring centre. Stands drop from the boss's lower
        // edge down to the ground (world Y=0 — local Y = -1.30 because the
        // boss is parented at world y=1.30).
        let root = SCNNode()
        let bossThickness: CGFloat = 0.10
        let bossSize: CGFloat = 1.22

        let body = SCNBox(width: bossSize, height: bossSize, length: bossThickness, chamferRadius: 0.02)
        body.materials = [MaterialMaker.lambert(color: UIColor(r: 240, g: 230, b: 200))]
        root.addChildNode(SCNNode(geometry: body))

        let face = SCNPlane(width: bossSize, height: bossSize)
        let faceMat = SCNMaterial()
        faceMat.lightingModel = .lambert
        faceMat.diffuse.contents = OlympicFaceMaker.image(size: 1024)
        face.materials = [faceMat]
        let faceNode = SCNNode(geometry: face)
        faceNode.position = SCNVector3(0, 0, Float(bossThickness / 2 + 0.001))
        root.addChildNode(faceNode)

        // Stand poles — drop from the boss bottom edge to ground level.
        let standMat = MaterialMaker.lambert(color: UIColor(white: 0.25, alpha: 1))
        let standHeight: CGFloat = TargetKind.olympic.bullseyeHeightMeters     // = 1.30
        let stand = SCNCylinder(radius: 0.04, height: standHeight)
        stand.materials = [standMat]
        for sx: Float in [-1, 1] {
            let n = SCNNode(geometry: stand)
            n.position = SCNVector3(sx * 0.4, -Float(standHeight) / 2, 0)
            root.addChildNode(n)
        }

        return root
    }

    // MARK: - Animal — Whitetail / Elk

    private static func deerNode(kind: TargetKind) -> SCNNode {
        let isElk = kind == .foamElk
        let coatColor   = isElk
            ? UIColor(r: 110, g: 88, b: 60)
            : UIColor(r: 175, g: 138, b: 96)
        let antlerColor = UIColor(r: 200, g: 178, b: 130)
        let bodyMat   = MaterialMaker.lambert(color: coatColor)
        let antlerMat = MaterialMaker.lambert(color: antlerColor)

        // Sizing (X = forward/back, Y = up/down, Z = side/broadside).
        let bodyL: CGFloat = isElk ? 1.40 : 1.10
        let bodyH: CGFloat = isElk ? 0.55 : 0.42
        let bodyW: CGFloat = isElk ? 0.42 : 0.32
        // Heart-vs-body offsets: heart at 1/3 from front, 1/3 from bottom.
        // Body extends: X from -bodyL*0.67 (tail) to +bodyL*0.33 (front of body).
        //               Y from -bodyH*0.33 (belly) to +bodyH*0.67 (spine).
        let bodyOffsetX: CGFloat = -bodyL * 0.17    // box centre is back of heart
        let bodyOffsetY: CGFloat =  bodyH * 0.17    // box centre is above heart
        // Top of each leg — intentionally placed INSIDE the body composite
        // so the leg cylinder visibly emerges from the chest/belly spheres
        // (no gap between leg top and body bottom). Was -bodyH*0.33 which
        // sat 2-3cm BELOW the body sphere extents, leaving a floating gap.
        let bellyLocalY: CGFloat = -bodyH * 0.20
        let frontLocalX: CGFloat =  bodyL * 0.33

        // Legs extend from belly down to the ground. The targetNode is
        // parented at world Y = bullseyeHeight, so local Y = 0 is the heart,
        // and ground is at local Y = -bullseyeHeight.
        let groundLocalY: CGFloat = -kind.bullseyeHeightMeters
        let legLen: CGFloat = bellyLocalY - groundLocalY       // positive

        let root = SCNNode()

        // 3-segment "barrel" body: chest sphere + hindquarter sphere + belly
        // fillet. Replaces the single SCNBox that read as a literal box even
        // through the painted patch. Each sphere is independently scaled
        // along X/Y/Z so the deer reads as a long-bodied quadruped instead
        // of an axis-aligned cube. The three nodes overlap slightly at the
        // body's mid-section so the silhouette joins smoothly.
        addBodySegment(to: root, material: bodyMat,
                       centre: SCNVector3(Float(bodyOffsetX) + Float(bodyL) * 0.22,
                                          Float(bodyOffsetY) + Float(bodyH) * 0.05,
                                          0),
                       size: SCNVector3(Float(bodyL) * 0.55,
                                        Float(bodyH) * 0.95,
                                        Float(bodyW) * 1.0))    // chest
        addBodySegment(to: root, material: bodyMat,
                       centre: SCNVector3(Float(bodyOffsetX) - Float(bodyL) * 0.28,
                                          Float(bodyOffsetY) + Float(bodyH) * 0.05,
                                          0),
                       size: SCNVector3(Float(bodyL) * 0.50,
                                        Float(bodyH) * 0.95,
                                        Float(bodyW) * 1.0))    // hindquarter
        addBodySegment(to: root, material: bodyMat,
                       centre: SCNVector3(Float(bodyOffsetX) - Float(bodyL) * 0.05,
                                          Float(bodyOffsetY) - Float(bodyH) * 0.05,
                                          0),
                       size: SCNVector3(Float(bodyL) * 0.45,
                                        Float(bodyH) * 0.78,
                                        Float(bodyW) * 0.92))   // mid-belly fillet

        // Four legs at body corners (front-left, front-right, back-left,
        // back-right). Each leg is wrapped in a NAMED HIP PIVOT node at
        // bellyLocalY so TargetMover can swing the leg from the hip, not
        // its centre. Track ground positions so we can drop a hoof at
        // each leg base.
        var legBases: [SCNVector3] = []
        for sxSign: CGFloat in [-1, 1] {            // -1 = back, +1 = front
            for szSign: CGFloat in [-1, 1] {        // -1/+1 = near/far broadside
                let xPos = sxSign > 0
                    ? frontLocalX - 0.12
                    : (-bodyL * 0.67) + 0.12
                let zPos = szSign * (bodyW / 2 - 0.04)

                // Hip pivot — at the TOP of the leg. Rotation around this
                // node's X axis makes the leg swing fore/aft from the hip.
                let hip = SCNNode()
                hip.position = SCNVector3(Float(xPos), Float(bellyLocalY), Float(zPos))
                let legId = "\(sxSign > 0 ? "F" : "B")\(szSign > 0 ? "F" : "N")"
                hip.name = "leg." + legId
                root.addChildNode(hip)

                let leg = SCNCylinder(radius: 0.038, height: legLen)
                leg.materials = [bodyMat]
                let legNode = SCNNode(geometry: leg)
                // Cylinder centre is half-length BELOW the hip.
                legNode.position = SCNVector3(0, Float(-legLen / 2), 0)
                hip.addChildNode(legNode)

                legBases.append(SCNVector3(Float(xPos), Float(groundLocalY), Float(zPos)))
            }
        }
        addHooves(to: root, legPositions: legBases, groundLocalY: Float(groundLocalY))

        // Neck/head anchored INSIDE the chest sphere's actual mass, not at
        // the bounding box's corner — the scaled-sphere chest doesn't
        // reach its bounding box corner (the surface curves IN), so a
        // neck base at the corner sits ~10cm OFF the visible chest
        // surface, leaving the deer's head visibly floating.
        //
        // Chest sphere: centre (bodyOffsetX + bodyL*0.22, bodyOffsetY +
        // bodyH*0.05), semi-axes (bodyL*0.275, bodyH*0.475). Place the
        // neck base at 30% of each semi-axis from center toward front-top
        // → well INSIDE the sphere mass. The neck cylinder then visibly
        // exits the chest's actual surface partway along its length and
        // connects to the head.
        let chestCenterX = bodyOffsetX + bodyL * 0.22
        let chestCenterY = bodyOffsetY + bodyH * 0.05
        let chestFrontX = chestCenterX + bodyL * 0.55 * 0.30   // 30% of semi-axis-X forward
        let chestTopY   = chestCenterY + bodyH * 0.95 * 0.35   // 35% of semi-axis-Y up
        // Head sits ~28cm forward + ~20cm above the chest's front-top.
        let headForwardOffset: CGFloat = isElk ? 0.36 : 0.30
        let headUpOffset: CGFloat      = isElk ? 0.28 : 0.22
        let headCentre = SCNVector3(
            Float(chestFrontX + headForwardOffset),
            Float(chestTopY + headUpOffset),
            0
        )

        // Neck — a cylinder spanning from chest_front_top to head_centre.
        // Cylinder geometry has its long axis along +Y by default; we
        // compute the rotation needed to point it toward the head.
        let neckBaseX = chestFrontX
        let neckBaseY = chestTopY
        let neckDX = CGFloat(headCentre.x) - neckBaseX
        let neckDY = CGFloat(headCentre.y) - neckBaseY
        let neckLen = sqrt(neckDX * neckDX + neckDY * neckDY)
        let neckAngle = atan2(neckDX, neckDY)  // angle from +Y toward +X
        let neck = SCNCylinder(radius: 0.075, height: neckLen)
        neck.materials = [bodyMat]
        let neckNode = SCNNode(geometry: neck)
        // Place neck CENTRE at midpoint between base and head.
        neckNode.position = SCNVector3(
            Float((neckBaseX + CGFloat(headCentre.x)) / 2),
            Float((neckBaseY + CGFloat(headCentre.y)) / 2),
            0
        )
        // Rotate around Z so cylinder axis points from base to head.
        neckNode.eulerAngles.z = -Float(neckAngle)
        root.addChildNode(neckNode)

        // Head — small box at the neck's tip. Stretched in X to read as a
        // snout from the side.
        let headW: CGFloat = isElk ? 0.38 : 0.32
        let headH: CGFloat = isElk ? 0.18 : 0.16
        let headD: CGFloat = isElk ? 0.17 : 0.15
        let headBox = SCNBox(width: headW, height: headH, length: headD, chamferRadius: 0.04)
        headBox.materials = [bodyMat]
        let headNode = SCNNode(geometry: headBox)
        headNode.position = headCentre
        root.addChildNode(headNode)

        // Eyes — two tiny dark spheres on the sides of the head, front third.
        let eyeCentre = SCNVector3(
            headCentre.x + Float(headW) * 0.20,   // toward snout end
            headCentre.y + Float(headH) * 0.10,   // upper half of the head
            headCentre.z
        )
        addEyes(to: root, headCentre: eyeCentre,
                spread: Float(headD) / 2 + 0.005,
                eyeRadius: 0.013)

        // Ears — splayed cards on the top-back of the head. Larger on elk.
        let earLen: CGFloat = isElk ? 0.14 : 0.11
        addEars(to: root,
                headTop: SCNVector3(headCentre.x - Float(headW) * 0.10,
                                    headCentre.y + Float(headH) * 0.45,
                                    headCentre.z),
                spread: Float(headD) / 2 - 0.005,
                length: earLen,
                material: bodyMat)

        // Antlers — pair of branched cylinders growing UP and slightly
        // OUTWARD from the top of the head. Each antler uses
        // makeBaseAnchoredLimb so the X-rotation tilts only the TIP
        // outward; the base stays planted on the head's top surface.
        // Earlier the rotation pivoted around the cylinder's CENTRE,
        // which dragged the base sideways too — making the antler "float"
        // away from the head by several cm.
        let antlerLen: CGFloat = isElk ? 0.60 : 0.40
        let antlerSpread: Float = isElk ? 0.10 : 0.07
        let headTopY = headCentre.y + Float(headH) * 0.40   // top of head box
        for side: CGFloat in [-1, 1] {
            // Main beam — base at head top, tilts outward at 0.45 rad.
            let mainBase = SCNVector3(
                headCentre.x - Float(headW) * 0.20,
                headTopY,
                Float(side) * antlerSpread
            )
            let main = makeBaseAnchoredLimb(
                radius: 0.014, length: antlerLen, material: antlerMat,
                base: mainBase,
                eulerAngles: SCNVector3(Float(side) * 0.45, 0, 0)
            )
            root.addChildNode(main)

            // Branch tine — base partway up the main beam, splayed
            // forward and outward.
            let branchBase = SCNVector3(
                headCentre.x - Float(headW) * 0.10,
                headTopY + Float(antlerLen) * 0.35,
                Float(side) * (antlerSpread + 0.04)
            )
            let branch = makeBaseAnchoredLimb(
                radius: 0.012, length: antlerLen * 0.55, material: antlerMat,
                base: branchBase,
                eulerAngles: SCNVector3(Float(side) * 0.95, 0, 0.1)
            )
            root.addChildNode(branch)

            if isElk {
                // Extra forward tine (g2) — distinctive elk feature.
                let g2Base = SCNVector3(
                    headCentre.x + Float(headW) * 0.10,
                    headTopY + Float(antlerLen) * 0.55,
                    Float(side) * (antlerSpread + 0.02)
                )
                let g2 = makeBaseAnchoredLimb(
                    radius: 0.011, length: antlerLen * 0.45, material: antlerMat,
                    base: g2Base,
                    eulerAngles: SCNVector3(Float(side) * 0.40, 0, -0.3)
                )
                root.addChildNode(g2)
            }
        }

        // White tail dab on the rear for whitetails.
        if !isElk {
            let tail = SCNBox(width: 0.04, height: 0.12, length: 0.12, chamferRadius: 0.02)
            tail.materials = [MaterialMaker.lambert(color: UIColor(white: 0.95, alpha: 1))]
            let n = SCNNode(geometry: tail)
            n.position = SCNVector3(
                Float(-bodyL * 0.67 - 0.02),
                Float(bodyOffsetY - 0.05),
                0
            )
            root.addChildNode(n)
        }

        // Painted-on kill zone — small coat-coloured disc-patch centred on
        // the HEART (not the body centre), sized just 1.4× the kill-zone
        // diameter. Earlier the patch covered the entire broadside, which
        // hid the rounded composite body behind a flat rectangle and made
        // the animal still read as boxy. With a small patch:
        //   - The rings get a soft coat-colored halo so they don't have a
        //     hard rim against the body, and
        //   - The rounded chest+rump+belly spheres show everywhere except
        //     the kill zone, so the animal silhouette reads as ORGANIC.
        let patchDiameter: CGFloat = CGFloat(kind.hitDiameterMeters) * 1.4
        let patch = makePaintedBroadsidePatch(
            coatColor: coatColor,
            bodyLengthMeters: patchDiameter,
            bodyHeightMeters: patchDiameter,
            hitDiameterMeters: CGFloat(kind.hitDiameterMeters),
            heartUVX: 0.5,   // heart at patch centre
            heartUVY: 0.5
        )
        // Centre the patch on the HEART (local origin (0,0,0)) — the body
        // composite sits around it. Push slightly out the broadside +Z so
        // it sits just outside the body skin.
        patch.position = SCNVector3(0, 0, Float(bodyW / 2 + 0.002))
        root.addChildNode(patch)

        return root
    }

    // MARK: - Animal — Wild Turkey

    private static func turkeyNode() -> SCNNode {
        let bodyColor   = UIColor(r: 60, g: 42, b: 32)
        let tailColor   = UIColor(r: 80, g: 58, b: 36)
        let headColor   = UIColor(r: 200, g: 180, b: 160)
        let wattleColor = UIColor(r: 200, g: 50, b: 40)
        let legColor    = UIColor(r: 120, g: 90, b: 50)

        let bodyMat   = MaterialMaker.lambert(color: bodyColor)
        let tailMat   = MaterialMaker.lambert(color: tailColor); tailMat.isDoubleSided = true
        let headMat   = MaterialMaker.lambert(color: headColor)
        let wattleMat = MaterialMaker.lambert(color: wattleColor)
        let legMat    = MaterialMaker.lambert(color: legColor)

        let kind: TargetKind = .foamTurkey
        let bodyL: CGFloat = 0.55
        let bodyH: CGFloat = 0.50
        let bodyW: CGFloat = 0.34

        // Heart in upper-front chest — body centre is BELOW and BEHIND heart.
        let bodyOffsetX: CGFloat = -bodyL * 0.20
        let bodyOffsetY: CGFloat = -bodyH * 0.15

        let groundLocalY: CGFloat = -kind.bullseyeHeightMeters
        let bellyLocalY: CGFloat = bodyOffsetY - bodyH / 2
        let legLen: CGFloat = bellyLocalY - groundLocalY

        let root = SCNNode()

        // Body — ovoid (sphere scaled).
        let body = SCNSphere(radius: 0.5)
        body.segmentCount = 12
        body.materials = [bodyMat]
        let bodyNode = SCNNode(geometry: body)
        bodyNode.scale = SCNVector3(Float(bodyL), Float(bodyH), Float(bodyW))
        bodyNode.position = SCNVector3(Float(bodyOffsetX), Float(bodyOffsetY), 0)
        root.addChildNode(bodyNode)

        // Two thin legs straight down from belly.
        for sz: CGFloat in [-1, 1] {
            let leg = SCNCylinder(radius: 0.018, height: legLen)
            leg.materials = [legMat]
            let n = SCNNode(geometry: leg)
            n.position = SCNVector3(
                Float(bodyOffsetX),
                Float((bellyLocalY + groundLocalY) / 2),
                Float(sz) * 0.06
            )
            root.addChildNode(n)
        }

        // Neck — thin cylinder rising from body top-front.
        let neckLen: CGFloat = 0.24
        let neck = SCNCylinder(radius: 0.035, height: neckLen)
        neck.materials = [headMat]
        let neckNode = SCNNode(geometry: neck)
        neckNode.position = SCNVector3(
            Float(bodyL * 0.05),
            Float(bodyOffsetY + bodyH * 0.45 + neckLen / 2),
            0
        )
        neckNode.eulerAngles.z = 0.15      // slight forward lean
        root.addChildNode(neckNode)

        // Head at top of neck.
        let head = SCNBox(width: 0.13, height: 0.10, length: 0.09, chamferRadius: 0.025)
        head.materials = [headMat]
        let headCentre = SCNVector3(
            Float(bodyL * 0.05 + 0.04),
            Float(bodyOffsetY + bodyH * 0.45 + neckLen + 0.03),
            0
        )
        let headNode = SCNNode(geometry: head)
        headNode.position = headCentre
        root.addChildNode(headNode)

        // Beady eyes on the side of the head.
        addEyes(to: root,
                headCentre: SCNVector3(headCentre.x + 0.025,
                                       headCentre.y + 0.01,
                                       headCentre.z),
                spread: 0.05,
                eyeRadius: 0.010)

        // Pointed beak — small dark cone in front of the head.
        let beak = SCNCone(topRadius: 0, bottomRadius: 0.022, height: 0.06)
        beak.materials = [MaterialMaker.lambert(color: UIColor(r: 220, g: 200, b: 150))]
        let beakNode = SCNNode(geometry: beak)
        beakNode.position = SCNVector3(
            headCentre.x + 0.07,
            headCentre.y - 0.005,
            0
        )
        beakNode.eulerAngles.z = -Float.pi / 2     // lie horizontal pointing +X
        root.addChildNode(beakNode)

        // Wattle (red) hanging from throat.
        let wattle = SCNSphere(radius: 0.035)
        wattle.segmentCount = 8
        wattle.materials = [wattleMat]
        let wattleNode = SCNNode(geometry: wattle)
        wattleNode.scale = SCNVector3(0.6, 1.0, 0.6)
        wattleNode.position = SCNVector3(
            Float(bodyL * 0.10),
            Float(bodyOffsetY + bodyH * 0.45 + neckLen - 0.04),
            0
        )
        root.addChildNode(wattleNode)

        // Folded wing on the visible broadside — a thin card hugging the body.
        let wing = SCNBox(width: bodyL * 0.55, height: bodyH * 0.45, length: 0.03,
                          chamferRadius: 0.03)
        wing.materials = [bodyMat]
        let wingNode = SCNNode(geometry: wing)
        wingNode.position = SCNVector3(
            Float(bodyOffsetX) + Float(bodyL) * 0.05,
            Float(bodyOffsetY) - Float(bodyH) * 0.10,
            Float(bodyW / 2) - 0.01
        )
        wingNode.eulerAngles.z = -0.08   // droop slightly toward tail
        root.addChildNode(wingNode)

        // Fanned tail — half-disc behind body, tilted up + back. Add radial
        // feather lines so it reads as a turkey fan instead of a brown plate.
        let fan = SCNPlane(width: 0.42, height: 0.55)
        fan.materials = [tailMat]
        let fanNode = SCNNode(geometry: fan)
        fanNode.position = SCNVector3(
            Float(bodyOffsetX - bodyL * 0.45),
            Float(bodyOffsetY + bodyH * 0.10),
            0
        )
        fanNode.eulerAngles.y = -Float.pi / 2      // face the camera broadside
        fanNode.eulerAngles.x = 0.25                // tilt back
        root.addChildNode(fanNode)

        // Feather ribs — thin dark slats radiating across the fan, fake
        // depth on the otherwise-flat tail card.
        for i in 0..<5 {
            let rib = SCNBox(width: 0.012, height: 0.50, length: 0.01,
                             chamferRadius: 0)
            rib.materials = [MaterialMaker.lambert(color: UIColor(r: 40, g: 28, b: 20))]
            let r = SCNNode(geometry: rib)
            let t = Float(i) / 4.0 - 0.5
            r.position = SCNVector3(
                fanNode.position.x - 0.005,
                fanNode.position.y - 0.02,
                t * 0.36
            )
            r.eulerAngles.y = -Float.pi / 2
            r.eulerAngles.z = t * 0.55      // splay outward like fan ribs
            root.addChildNode(r)
        }

        // Kill zone: kept circular for the turkey since the body is ovoid
        // (an SCNPlane sized to bodyL×bodyH would overhang the spherical
        // silhouette and look worse). Outer ring tinted to the BODY coat
        // colour so the rim blends with the dark feathers instead of cutting
        // a hard edge.
        let patch = makePaintedBroadsidePatch(
            coatColor: bodyColor,
            bodyLengthMeters: bodyL * 0.85,         // smaller patch, hugs body
            bodyHeightMeters: bodyH * 0.85,
            hitDiameterMeters: CGFloat(kind.hitDiameterMeters),
            heartUVX: 0.5,                          // heart at patch centre
            heartUVY: 0.5
        )
        patch.position = SCNVector3(0, 0, Float(bodyW / 2 + 0.002))
        root.addChildNode(patch)

        return root
    }

    // MARK: - Animal — Wild Boar

    private static func boarNode() -> SCNNode {
        let coatColor  = UIColor(r: 56, g: 44, b: 32)
        let snoutColor = UIColor(r: 70, g: 56, b: 44)
        let tuskColor  = UIColor(r: 232, g: 224, b: 198)
        let bodyMat  = MaterialMaker.lambert(color: coatColor)
        let snoutMat = MaterialMaker.lambert(color: snoutColor)
        let tuskMat  = MaterialMaker.lambert(color: tuskColor)

        let kind: TargetKind = .foamBoar
        let bodyL: CGFloat = 1.00
        let bodyH: CGFloat = 0.40
        let bodyW: CGFloat = 0.42

        let bodyOffsetX: CGFloat = -bodyL * 0.17
        let bodyOffsetY: CGFloat =  bodyH * 0.17
        // Top of each leg — placed INSIDE the body composite so the leg
        // visibly emerges from the chest/belly spheres without a gap.
        let bellyLocalY: CGFloat = -bodyH * 0.20
        let frontLocalX: CGFloat =  bodyL * 0.33

        let groundLocalY: CGFloat = -kind.bullseyeHeightMeters
        let legLen: CGFloat = bellyLocalY - groundLocalY
        let legCentreY: CGFloat = (bellyLocalY + groundLocalY) / 2

        let root = SCNNode()

        // Stocky boar body — chest with a HUMPED shoulder (taller than the
        // hindquarter, classic boar silhouette), broad mid-belly, smaller
        // hindquarter. Three scaled spheres replace the single SCNBox so
        // the boar reads as round-bodied instead of as a literal cube.
        addBodySegment(to: root, material: bodyMat,
                       centre: SCNVector3(Float(bodyOffsetX) + Float(bodyL) * 0.20,
                                          Float(bodyOffsetY) + Float(bodyH) * 0.12,
                                          0),
                       size: SCNVector3(Float(bodyL) * 0.58,
                                        Float(bodyH) * 1.20,                  // tall humped shoulder
                                        Float(bodyW) * 1.05))   // chest+hump
        addBodySegment(to: root, material: bodyMat,
                       centre: SCNVector3(Float(bodyOffsetX) - Float(bodyL) * 0.28,
                                          Float(bodyOffsetY) - Float(bodyH) * 0.02,
                                          0),
                       size: SCNVector3(Float(bodyL) * 0.46,
                                        Float(bodyH) * 0.88,
                                        Float(bodyW) * 0.92))   // hindquarter (lower)
        addBodySegment(to: root, material: bodyMat,
                       centre: SCNVector3(Float(bodyOffsetX) - Float(bodyL) * 0.05,
                                          Float(bodyOffsetY) - Float(bodyH) * 0.08,
                                          0),
                       size: SCNVector3(Float(bodyL) * 0.50,
                                        Float(bodyH) * 0.85,
                                        Float(bodyW) * 1.0))    // broad belly

        // Four short legs. Drop hooves at each base.
        var legBases: [SCNVector3] = []
        for sxSign: CGFloat in [-1, 1] {
            for szSign: CGFloat in [-1, 1] {
                let leg = SCNCylinder(radius: 0.045, height: legLen)
                leg.materials = [bodyMat]
                let n = SCNNode(geometry: leg)
                let xPos = sxSign > 0
                    ? frontLocalX - 0.10
                    : (-bodyL * 0.67) + 0.10
                let zPos = szSign * (bodyW / 2 - 0.04)
                n.position = SCNVector3(Float(xPos), Float(legCentreY), Float(zPos))
                root.addChildNode(n)
                legBases.append(SCNVector3(Float(xPos), Float(groundLocalY), Float(zPos)))
            }
        }
        addHooves(to: root, legPositions: legBases, groundLocalY: Float(groundLocalY))

        // Forward snout — anchored INSIDE the boar's humped chest sphere
        // so it visibly emerges from the chest mass. Boar chest centre at
        // (bodyOffsetX + bodyL*0.20, bodyOffsetY + bodyH*0.12), semi-axes
        // (bodyL*0.29, bodyH*0.60). Use 30% of forward semi-axis (inside
        // the sphere) as the snout's BACK edge — snout extends forward
        // from there. Vertical: pigs' snouts come off the upper-front of
        // the face, slightly below the hump top — use 30% up from chest
        // centre.
        let boarChestCenterX = bodyOffsetX + bodyL * 0.20
        let boarChestCenterY = bodyOffsetY + bodyH * 0.12
        let snoutBackX = boarChestCenterX + bodyL * 0.58 * 0.30
        let snoutMidY  = boarChestCenterY + bodyH * 1.20 * 0.15
        let snout = SCNBox(width: 0.30, height: 0.22, length: 0.22, chamferRadius: 0.05)
        snout.materials = [snoutMat]
        let snoutNode = SCNNode(geometry: snout)
        let snoutCentre = SCNVector3(
            Float(snoutBackX + 0.15),    // snout extends forward of its back edge
            Float(snoutMidY),
            0
        )
        snoutNode.position = snoutCentre
        snoutNode.eulerAngles.z = -0.12      // angled slightly down
        root.addChildNode(snoutNode)

        // Two nostril holes on the front of the snout.
        for side: Float in [-1, 1] {
            let nostril = SCNSphere(radius: 0.015)
            nostril.segmentCount = 5
            nostril.materials = [featureMat]
            let n = SCNNode(geometry: nostril)
            n.position = SCNVector3(snoutCentre.x + 0.14,
                                    snoutCentre.y + 0.02,
                                    side * 0.05)
            root.addChildNode(n)
        }

        // Eyes — anchored to the SNOUT's upper-back sides (boar has no
        // separate head, the snout is the head). Eyes sit on the snout's
        // top-back corners.
        addEyes(to: root,
                headCentre: SCNVector3(snoutCentre.x - 0.08,    // back of snout
                                       snoutCentre.y + 0.07,    // upper half
                                       snoutCentre.z),
                spread: 0.10,                                    // snout half-width
                eyeRadius: 0.014)

        // Small triangular ears — anchored to the snout's top-back, NOT
        // the old "spine" location which was floating well above the snout.
        addEars(to: root,
                headTop: SCNVector3(snoutCentre.x - 0.10,    // just behind snout
                                    snoutCentre.y + 0.11,    // top of snout
                                    snoutCentre.z),
                spread: 0.09,                                 // sit close together
                length: 0.08,                                 // smaller boar ears
                material: bodyMat)

        // Two upward-curving tusks, base-pivoted so the Z tilt curves the
        // TIP forward+up without dragging the base off the snout.
        for side: CGFloat in [-1, 1] {
            let tuskBase = SCNVector3(
                snoutCentre.x + 0.08,           // forward third of snout
                Float(snoutCentre.y) - 0.05,    // lower half of snout
                Float(side) * 0.06              // sides of snout
            )
            let tusk = makeBaseAnchoredLimb(
                radius: 0.012, length: 0.16, material: tuskMat,
                base: tuskBase,
                eulerAngles: SCNVector3(Float(side) * 0.35, 0, -0.8)
            )
            root.addChildNode(tusk)
        }

        // Spine bristles removed — they were anchored to spineLocalY which
        // was the old box body's top edge. With the sphere composite the
        // bristles ended up floating well above the rump. Boars are
        // recognisable without them.

        // Painted-on kill zone — small disc-patch on the heart (see deerNode
        // for rationale). 1.4× kill-zone diameter so rings have a soft
        // coat-coloured halo without hiding the rounded body composite.
        let patchDiameter: CGFloat = CGFloat(kind.hitDiameterMeters) * 1.4
        let patch = makePaintedBroadsidePatch(
            coatColor: coatColor,
            bodyLengthMeters: patchDiameter,
            bodyHeightMeters: patchDiameter,
            hitDiameterMeters: CGFloat(kind.hitDiameterMeters),
            heartUVX: 0.5,
            heartUVY: 0.5
        )
        patch.position = SCNVector3(0, 0, Float(bodyW / 2 + 0.002))
        root.addChildNode(patch)

        return root
    }

    /// Z-coordinate in `targetFaceNode`'s local space at which the
    /// bullet-hole decal should be placed so it sits in FRONT of any
    /// painted scoring patch + body geometry.
    ///
    /// Necessary because `MarksmanScene.loose` builds the bullet's
    /// world-space landing point from a thin-paper-target assumption
    /// (`bossFrontOffset = 5.5 cm` ahead of the bullseye anchor). For
    /// animal targets the body is 30-42 cm deep and the painted
    /// kill-zone patch sits flush against the body's broadside face
    /// at `bodyW/2 + 0.002` — well in front of where the 5.5 cm
    /// offset lands. Without this override the decal renders BEHIND
    /// the painted patch and is invisible whenever follow-cam zooms
    /// in on an 8+ hit.
    static func bulletHoleFrontZ(for kind: TargetKind) -> Float {
        switch kind {
        case .foamWhitetail, .foamBoar:
            // bodyW = 0.32 (deer) / 0.42 (boar), patch at bodyW/2 + 0.002.
            // Use the deer's depth — boar is wider so this still sits
            // in front of the deer patch and inside the boar profile.
            return Float(0.32 / 2 + 0.005)
        case .foamElk:
            // bodyW = 0.42 in deerNode for elk.
            return Float(0.42 / 2 + 0.005)
        case .foamTurkey:
            // bodyW = 0.34 in turkeyNode.
            return Float(0.34 / 2 + 0.005)
        default:
            return 0.005
        }
    }

    // MARK: - Shared painted broadside patch

    /// Build a body-face-sized opaque plane that sits flush against the body
    /// box's +Z face. The plane's diffuse texture is the coat colour with
    /// scoring rings painted at the heart's UV position — the result reads
    /// as paint on the foam animal instead of as a separate disc floating
    /// off the side.
    ///
    /// The caller is responsible for positioning the returned node so the
    /// plane's centre lines up with the body box's centre — typically
    /// `SCNVector3(bodyOffsetX, bodyOffsetY, bodyW/2 + 0.002)`.
    private static func makePaintedBroadsidePatch(
        coatColor: UIColor,
        bodyLengthMeters: CGFloat,
        bodyHeightMeters: CGFloat,
        hitDiameterMeters: CGFloat,
        heartUVX: CGFloat,
        heartUVY: CGFloat
    ) -> SCNNode {
        let plane = SCNPlane(width: bodyLengthMeters, height: bodyHeightMeters)
        let img = AnimalKillZoneMaker.paintedFaceImage(
            coatColor: coatColor,
            bodyLengthMeters: bodyLengthMeters,
            bodyHeightMeters: bodyHeightMeters,
            hitDiameterMeters: hitDiameterMeters,
            heartUVX: heartUVX,
            heartUVY: heartUVY
        )
        let mat = SCNMaterial()
        mat.lightingModel = .lambert
        mat.diffuse.contents = img
        // The image has transparent pixels EVERYWHERE OUTSIDE THE RINGS.
        // Set the same image as the transparency mask so SceneKit uses the
        // image's alpha channel to cut out the surround — only the painted
        // rings render; the rounded body composite shows through where
        // the rings aren't.
        mat.transparent.contents = img
        mat.isDoubleSided = true
        plane.materials = [mat]
        return SCNNode(geometry: plane)
    }

    // MARK: - Steel plate

    /// AR500-style circular steel plate hanging from a high frame.
    /// Centered at world (0, bullseyeHeight, 0) — the plate face is the
    /// scoring surface; concentric scoring lives in Scoring.steelScore.
    private static func steelPlateNode() -> SCNNode {
        let root = SCNNode()

        let plateColor = UIColor(white: 0.42, alpha: 1)
        let plateRimColor = UIColor(white: 0.22, alpha: 1)
        let chainColor = UIColor(white: 0.18, alpha: 1)
        let postColor = UIColor(red: 0.20, green: 0.14, blue: 0.10, alpha: 1)
        let crossColor = UIColor(red: 0.30, green: 0.22, blue: 0.16, alpha: 1)

        let plateRadius: CGFloat = 0.15
        let plateThickness: CGFloat = 0.018

        // ── Plate face ──
        let plate = SCNCylinder(radius: plateRadius, height: plateThickness)
        plate.radialSegmentCount = 28
        plate.materials = [MaterialMaker.lambert(color: plateColor)]
        let plateNode = SCNNode(geometry: plate)
        plateNode.eulerAngles.x = .pi / 2
        root.addChildNode(plateNode)

        // Darker rim — thin torus around the plate edge for shadow definition.
        let rim = SCNTorus(ringRadius: plateRadius, pipeRadius: 0.005)
        rim.materials = [MaterialMaker.lambert(color: plateRimColor)]
        let rimNode = SCNNode(geometry: rim)
        rimNode.eulerAngles.x = .pi / 2
        root.addChildNode(rimNode)

        // Center mark — small "X" target painted on the plate.
        let xMat = MaterialMaker.lambert(color: UIColor.white.withAlphaComponent(0.95))
        for angle in [Float.pi / 4, -Float.pi / 4] {
            let bar = SCNBox(width: 0.04, height: 0.005, length: 0.002, chamferRadius: 0)
            bar.materials = [xMat]
            let n = SCNNode(geometry: bar)
            n.eulerAngles.z = angle
            n.position = SCNVector3(0, 0, Float(plateThickness) / 2 + 0.001)
            root.addChildNode(n)
        }

        // ── Hanging frame ──
        // Two posts + a crossbeam above the plate. Chains drop from the
        // crossbeam to the plate's top arc.
        let postHeight: CGFloat = 0.95
        let postYOffset: Float = Float(postHeight) / 2 + 0.30   // crossbeam sits at ~+0.30 above plate
        for side: Float in [-1, 1] {
            let post = SCNCylinder(radius: 0.025, height: postHeight)
            post.radialSegmentCount = 10
            post.materials = [MaterialMaker.lambert(color: postColor)]
            let postNode = SCNNode(geometry: post)
            postNode.position = SCNVector3(side * 0.32, postYOffset - Float(postHeight) / 2 - 0.30, 0)
            // Anchor the bottom of the post to the ground a bit below the
            // plate centre — the plate is at y=0 locally, the ground is
            // far below, so we extend the post downward from its mounting.
            postNode.position.y = -Float(postHeight) / 2 + 0.18
            root.addChildNode(postNode)
        }

        let crossLength: CGFloat = 0.78
        let cross = SCNBox(width: crossLength, height: 0.045, length: 0.045, chamferRadius: 0.003)
        cross.materials = [MaterialMaker.lambert(color: crossColor)]
        let crossNode = SCNNode(geometry: cross)
        crossNode.position = SCNVector3(0, 0.32, 0)
        root.addChildNode(crossNode)

        // Chains — two simple cylinders from the crossbeam down to the plate.
        for side: Float in [-1, 1] {
            let chain = SCNCylinder(radius: 0.005, height: 0.30)
            chain.materials = [MaterialMaker.lambert(color: chainColor)]
            let chainNode = SCNNode(geometry: chain)
            chainNode.position = SCNVector3(side * 0.10, 0.16, 0)
            root.addChildNode(chainNode)
        }

        return root
    }

    // MARK: - Glass bottles

    /// Procedural glass bottle for the bottle-blasting mode. Body + shoulder
    /// + neck + cap. Sized per `kind` (.bottleSmall / .bottleMedium /
    /// .bottleLarge). The visible bottle sits on a short fence-rail mount so
    /// it reads as "lined up to be shot", not floating.
    ///
    /// Bullseye position (0,0,0 in local space) is the bottle's body center
    /// — Scoring.bottleScore treats a hit within `target.hitDiameterMeters/2`
    /// as a shatter.
    private static func bottleNode(kind: TargetKind) -> SCNNode {
        precondition(kind.isBottle, "bottleNode requires a bottle TargetKind")

        let root = SCNNode()

        // Per-size body dimensions.
        let bodyHeight: CGFloat
        let bodyRadius: CGFloat
        let glassTint: UIColor
        switch kind {
        case .bottleSmall:
            bodyHeight = 0.20
            bodyRadius = 0.035   // 7cm diameter
            glassTint = UIColor(red: 0.45, green: 0.20, blue: 0.10, alpha: 0.85)  // brown beer
        case .bottleMedium:
            bodyHeight = 0.26
            bodyRadius = 0.050   // 10cm diameter
            glassTint = UIColor(red: 0.20, green: 0.45, blue: 0.30, alpha: 0.85)  // green
        case .bottleLarge:
            bodyHeight = 0.32
            bodyRadius = 0.070   // 14cm diameter
            glassTint = UIColor(red: 0.30, green: 0.16, blue: 0.16, alpha: 0.85)  // dark wine
        default:
            bodyHeight = 0.20
            bodyRadius = 0.035
            glassTint = UIColor.gray
        }

        let glassMat = MaterialMaker.lambert(color: glassTint)
        glassMat.transparency = 0.78   // semi-transparent glass feel

        // ── Body ──
        let body = SCNCylinder(radius: bodyRadius, height: bodyHeight * 0.65)
        body.radialSegmentCount = 16
        body.materials = [glassMat]
        let bodyNode = SCNNode(geometry: body)
        bodyNode.position = SCNVector3(0, -Float(bodyHeight) * 0.05, 0)
        root.addChildNode(bodyNode)

        // ── Shoulder (narrowing cone) ──
        let shoulder = SCNCone(
            topRadius: bodyRadius * 0.42,
            bottomRadius: bodyRadius,
            height: bodyHeight * 0.18
        )
        shoulder.radialSegmentCount = 16
        shoulder.materials = [glassMat]
        let shoulderNode = SCNNode(geometry: shoulder)
        shoulderNode.position = SCNVector3(0, Float(bodyHeight) * 0.28, 0)
        root.addChildNode(shoulderNode)

        // ── Neck ──
        let neckHeight = bodyHeight * 0.20
        let neckRadius = bodyRadius * 0.40
        let neck = SCNCylinder(radius: neckRadius, height: neckHeight)
        neck.radialSegmentCount = 12
        neck.materials = [glassMat]
        let neckNode = SCNNode(geometry: neck)
        neckNode.position = SCNVector3(0, Float(bodyHeight) * 0.45, 0)
        root.addChildNode(neckNode)

        // ── Cap ──
        let capColor = UIColor(red: 0.55, green: 0.50, blue: 0.40, alpha: 1)
        let cap = SCNCylinder(radius: neckRadius * 1.18, height: bodyHeight * 0.04)
        cap.materials = [MaterialMaker.lambert(color: capColor)]
        let capNode = SCNNode(geometry: cap)
        capNode.position = SCNVector3(0, Float(bodyHeight) * 0.58, 0)
        root.addChildNode(capNode)

        // ── Fence rail under the bottle (small mount so it reads as
        //    "sitting on something"). Same wood color as the steel-plate
        //    posts.
        let railColor = UIColor(red: 0.20, green: 0.14, blue: 0.10, alpha: 1)
        let rail = SCNBox(width: bodyRadius * 5, height: 0.04, length: 0.05, chamferRadius: 0.005)
        rail.materials = [MaterialMaker.lambert(color: railColor)]
        let railNode = SCNNode(geometry: rail)
        railNode.position = SCNVector3(0, -Float(bodyHeight) * 0.42, 0)
        root.addChildNode(railNode)

        return root
    }
}
