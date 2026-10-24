import SceneKit
import UIKit
import simd
import RidgeshotCore

/// Low-poly trees with irregular silhouettes — canopies are clusters of overlapping
/// spheres (deciduous) or jittered offset cones (pines). Trunks have visible branch
/// stubs so they don't read as just a stick + cone.
enum TreeMaker {

    /// Pick the right vegetation for the scene's theme. Desert gets cacti + dry brush;
    /// other themes get the pine + deciduous mix.
    static func vegetation(palette: Palette, theme: SceneTheme, isFar: Bool) -> SCNNode {
        switch theme {
        case .desertCanyon:
            // 70/30 saguaro vs barrel/dead bush so the desert reads as sparse + arid.
            return Bool.random() && Bool.random()
                ? deadBush(palette: palette)
                : saguaroCactus(palette: palette, isFar: isFar)
        case .alpineMeadow, .forestClearing, .coastalBluff:
            return tree(palette: palette, isFar: isFar)
        }
    }

    static func tree(palette: Palette, isFar: Bool) -> SCNNode {
        pooled("tree|\(palette.foliage)|\(palette.foliageDark)|\(isFar)") {
            // 60/40 pine vs deciduous so a forest reads as mixed.
            Bool.random() && Bool.random() && Bool.random()
                ? deciduous(palette: palette, isFar: isFar)
                : pine(palette: palette, isFar: isFar)
        }
    }

    // MARK: - Variant pool

    /// A pine is hundreds of leaf cards; building ~100 plants per scene was
    /// tens of thousands of nodes/geometries/materials — seconds of main-thread
    /// build, thousands of draw calls, and a matching teardown stall. Instead
    /// we build a few variants per kind, merge each into ONE geometry with
    /// `flattenedClone()`, and hand out `clone()`s (which share that geometry).
    private static var variantPool: [String: [SCNNode]] = [:]
    private static let variantsPerKind = 5

    private static func pooled(_ key: String, build: () -> SCNNode) -> SCNNode {
        if variantPool.count > 24 { variantPool.removeAll() }
        var variants = variantPool[key] ?? []
        if variants.count < variantsPerKind {
            let variant = build().flattenedClone()
            variants.append(variant)
            variantPool[key] = variants
            return variant.clone()
        }
        return variants.randomElement()!.clone()
    }

    // MARK: - Pine (most common)

    private static func pine(palette: Palette, isFar: Bool) -> SCNNode {
        let root = SCNNode()
        // Trunk is short and only the BOTTOM portion is visible — foliage covers
        // anything above it. No brown poking out the top of the tree.
        let visibleTrunkHeight: CGFloat = CGFloat.random(in: 0.40...0.75)
        let trunkRadius: CGFloat = CGFloat.random(in: 0.09...0.13)
        let leafColor = isFar ? palette.foliage : palette.foliageDark
        let leafColorLight = palette.foliage

        addTrunk(to: root, height: visibleTrunkHeight, radius: trunkRadius)

        // Shared materials so flattening yields one element per colour, not per card.
        let darkMat = MaterialMaker.lambert(color: leafColor)
        darkMat.isDoubleSided = true
        let lightMat = MaterialMaker.lambert(color: leafColorLight)
        lightMat.isDoubleSided = true

        // Layered foliage — stacked CIRCULAR LAYERS of small rectangular "leaf cards"
        // fanning out radially. Each layer narrower than the one below, forming a
        // pine-cone silhouette. Layers stack from baseY (just above the visible trunk)
        // up to topY (where the green pointed crown sits).
        let layerCount = Int.random(in: 8...11)
        let baseY = Float(visibleTrunkHeight) * 0.85       // foliage starts just below trunk top so the seam is hidden
        let layerSpacing: Float = 0.18
        let baseRadius: Float = Float.random(in: 0.55...0.80)

        for layer in 0..<layerCount {
            let t = Float(layer) / Float(layerCount - 1)              // 0 (base) → 1 (top)
            let layerRadius = baseRadius * (1.0 - 0.82 * t)            // tapers to ~18% at top
            if layerRadius < 0.05 { break }

            let leafCount = max(12, Int(layerRadius * 70))
            let layerY = baseY + Float(layer) * layerSpacing

            // Outer ring of leaves — fans out around the periphery.
            for i in 0..<leafCount {
                let angle = Float(i) / Float(leafCount) * (2 * Float.pi) + Float.random(in: -0.15...0.15)
                let r = layerRadius * Float.random(in: 0.65...1.0)
                let leafWidth: CGFloat = CGFloat.random(in: 0.10...0.16)
                let leafHeight: CGFloat = CGFloat.random(in: 0.18...0.26)
                let card = SCNPlane(width: leafWidth, height: leafHeight)
                card.materials = [i % 4 == 0 ? lightMat : darkMat]
                let cardNode = SCNNode(geometry: card)

                let lx = r * cos(angle)
                let lz = r * sin(angle)
                let lyJitter = Float.random(in: -0.03...0.03)
                cardNode.position = SCNVector3(lx, layerY + lyJitter, lz)
                cardNode.eulerAngles = SCNVector3(
                    Float.random(in: -0.35 ... -0.1),
                    angle + Float.pi / 2,
                    Float.random(in: -0.25...0.25)
                )
                cardNode.castsShadow = false
                root.addChildNode(cardNode)
            }
            // Inner fill — a smaller ring close to the trunk so the trunk isn't visible
            // through gaps. Critical for the top of the tree where layer radius is small.
            let fillCount = max(6, leafCount / 3)
            for j in 0..<fillCount {
                let angle = Float(j) / Float(fillCount) * (2 * Float.pi)
                let r = layerRadius * 0.30
                let card = SCNPlane(width: 0.12, height: 0.16)
                card.materials = [darkMat]
                let cardNode = SCNNode(geometry: card)
                cardNode.position = SCNVector3(r * cos(angle), layerY, r * sin(angle))
                cardNode.eulerAngles = SCNVector3(0, angle + Float.pi / 2, 0)
                cardNode.castsShadow = false
                root.addChildNode(cardNode)
            }
        }

        // Top crown — a GREEN cone covering the apex of the tree. Tall enough to
        // definitively hide any geometry above the last foliage layer.
        let topY = baseY + Float(layerCount) * layerSpacing
        let crownCone = SCNCone(topRadius: 0.0, bottomRadius: 0.16, height: 0.42)
        crownCone.materials = [MaterialMaker.lambert(color: leafColorLight)]
        let crownNode = SCNNode(geometry: crownCone)
        crownNode.position = SCNVector3(0, topY - 0.06, 0)   // overlap into the top layer
        crownNode.castsShadow = false
        root.addChildNode(crownNode)

        let scale = Float.random(in: 0.85...1.20)
        root.scale = SCNVector3(scale, scale, scale)
        return root
    }

    // MARK: - Deciduous

    private static func deciduous(palette: Palette, isFar: Bool) -> SCNNode {
        let root = SCNNode()
        let trunkHeight: CGFloat = CGFloat.random(in: 1.6...2.4)
        let trunkRadius: CGFloat = CGFloat.random(in: 0.11...0.15)
        let leafColor = isFar ? palette.foliage : palette.foliageDark
        let leafLight = palette.foliage  // slightly brighter highlight clumps

        addTrunk(to: root, height: trunkHeight, radius: trunkRadius)
        addBranchStubs(to: root, trunkHeight: trunkHeight, count: Int.random(in: 4...7))

        // Canopy — cluster of overlapping spheres for an organic blob silhouette.
        let canopyCenter = SCNNode()
        canopyCenter.position = SCNVector3(0, Float(trunkHeight) + 0.4, 0)
        root.addChildNode(canopyCenter)

        let darkMat = MaterialMaker.lambert(color: leafColor)
        let lightMat = MaterialMaker.lambert(color: leafLight)
        let clumpCount = Int.random(in: 6...10)
        for i in 0..<clumpCount {
            let r = CGFloat.random(in: 0.45...0.85)
            let sphere = SCNSphere(radius: r)
            sphere.segmentCount = 8  // low-poly faceted look
            // Mix the lighter color for some clumps to add depth.
            sphere.materials = [(i % 3 == 0) ? lightMat : darkMat]
            let n = SCNNode(geometry: sphere)
            // Distribute clumps in a flattened ellipsoid.
            let theta = Float.random(in: 0...(2 * Float.pi))
            let radiusXZ = Float.random(in: 0...0.55)
            n.position = SCNVector3(
                radiusXZ * cos(theta),
                Float.random(in: -0.35...0.40),
                radiusXZ * sin(theta)
            )
            canopyCenter.addChildNode(n)
        }

        let scale = Float.random(in: 0.85...1.2)
        root.scale = SCNVector3(scale, scale, scale)
        return root
    }

    // MARK: - Shared parts

    private static func addTrunk(to root: SCNNode, height: CGFloat, radius: CGFloat) {
        let trunkColor = UIColor(red: 0.30, green: 0.20, blue: 0.14, alpha: 1)
        let trunk = SCNCylinder(radius: radius, height: height)
        trunk.radialSegmentCount = 10
        trunk.materials = [MaterialMaker.lambert(color: trunkColor)]
        let trunkNode = SCNNode(geometry: trunk)
        trunkNode.position = SCNVector3(0, Float(height / 2), 0)
        // Slight random lean.
        trunkNode.eulerAngles = SCNVector3(
            Float.random(in: -0.04...0.04),
            Float.random(in: 0...(2 * Float.pi)),
            Float.random(in: -0.04...0.04)
        )
        root.addChildNode(trunkNode)
    }

    private static func addBranchStubs(to root: SCNNode, trunkHeight: CGFloat, count: Int) {
        let branchColor = UIColor(red: 0.22, green: 0.14, blue: 0.08, alpha: 1)
        let branchMat = MaterialMaker.lambert(color: branchColor)
        for _ in 0..<count {
            let len: CGFloat = CGFloat.random(in: 0.18...0.40)
            let branch = SCNCylinder(radius: 0.018, height: len)
            branch.materials = [branchMat]
            let n = SCNNode(geometry: branch)
            // Mount partway up the trunk and angle outward.
            let yMount = Float.random(in: 0.35...0.85) * Float(trunkHeight)
            let theta = Float.random(in: 0...(2 * Float.pi))
            n.position = SCNVector3(
                cos(theta) * Float(len / 2) * 0.85,
                yMount,
                sin(theta) * Float(len / 2) * 0.85
            )
            // Tilt the branch up & outward.
            n.eulerAngles = SCNVector3(
                Float.random(in: -1.0 ... -0.4),
                theta,
                0
            )
            root.addChildNode(n)
        }
    }

    // MARK: - Bushes

    static func bush(palette: Palette) -> SCNNode {
        pooled("bush|\(palette.foliage)") { buildBush(palette: palette) }
    }

    private static func buildBush(palette: Palette) -> SCNNode {
        let root = SCNNode()
        let mat = MaterialMaker.lambert(color: palette.foliage)
        let count = Int.random(in: 2...4)
        for _ in 0..<count {
            let radius = CGFloat.random(in: 0.18...0.36)
            let sphere = SCNSphere(radius: radius)
            sphere.segmentCount = 8
            sphere.materials = [mat]
            let n = SCNNode(geometry: sphere)
            n.position = SCNVector3(
                Float.random(in: -0.25...0.25),
                Float(radius * 0.6),
                Float.random(in: -0.25...0.25)
            )
            root.addChildNode(n)
        }
        return root
    }

    // MARK: - Desert vegetation

    /// Saguaro-style cactus: thick green trunk with 0-2 arm branches pointing up.
    /// Iconic enough that just spotting one tells the player "this is the desert".
    static func saguaroCactus(palette: Palette, isFar: Bool) -> SCNNode {
        pooled("saguaro|\(isFar)") { buildSaguaro(palette: palette, isFar: isFar) }
    }

    private static func buildSaguaro(palette: Palette, isFar: Bool) -> SCNNode {
        let root = SCNNode()
        let cactusGreen = isFar
            ? UIColor(red: 0.32, green: 0.46, blue: 0.30, alpha: 1)
            : UIColor(red: 0.40, green: 0.55, blue: 0.35, alpha: 1)
        let mat = MaterialMaker.lambert(color: cactusGreen)

        // Main trunk — tall capsule
        let trunkHeight: CGFloat = CGFloat.random(in: 1.6...2.6)
        let trunkRadius: CGFloat = CGFloat.random(in: 0.12...0.18)
        let trunk = SCNCapsule(capRadius: trunkRadius, height: trunkHeight)
        trunk.radialSegmentCount = 12
        trunk.materials = [mat]
        let trunkNode = SCNNode(geometry: trunk)
        trunkNode.position = SCNVector3(0, Float(trunkHeight / 2), 0)
        root.addChildNode(trunkNode)

        // Arms — 0, 1, or 2, mounted partway up the trunk, angled outward then bent up.
        let armCount = Int.random(in: 0...2)
        for armIdx in 0..<armCount {
            let armSide: Float = armIdx == 0 ? 1 : -1
            let armRadius: CGFloat = trunkRadius * 0.75
            let armOutLength: CGFloat = CGFloat.random(in: 0.30...0.55)
            let armUpLength: CGFloat = CGFloat.random(in: 0.55...0.90)
            let mountY = Float(trunkHeight) * Float.random(in: 0.45...0.65)

            // Horizontal segment
            let armOut = SCNCapsule(capRadius: armRadius, height: armOutLength)
            armOut.materials = [mat]
            let armOutNode = SCNNode(geometry: armOut)
            armOutNode.position = SCNVector3(armSide * Float(armOutLength / 2), mountY, 0)
            armOutNode.eulerAngles.z = -armSide * Float.pi / 2
            root.addChildNode(armOutNode)

            // Vertical segment rising from the elbow
            let armUp = SCNCapsule(capRadius: armRadius, height: armUpLength)
            armUp.materials = [mat]
            let armUpNode = SCNNode(geometry: armUp)
            armUpNode.position = SCNVector3(
                armSide * Float(armOutLength),
                mountY + Float(armUpLength / 2),
                0
            )
            root.addChildNode(armUpNode)
        }

        let scale = Float.random(in: 0.85...1.20)
        root.scale = SCNVector3(scale, scale, scale)
        return root
    }

    /// Low, dry tumbleweed-style bush — sparse brown branches.
    static func deadBush(palette: Palette) -> SCNNode {
        pooled("deadBush") { buildDeadBush(palette: palette) }
    }

    private static func buildDeadBush(palette: Palette) -> SCNNode {
        let root = SCNNode()
        let branchColor = UIColor(red: 0.42, green: 0.32, blue: 0.20, alpha: 1)
        let mat = MaterialMaker.lambert(color: branchColor)

        // 5-9 spindly branches radiating from a low centre.
        let branchCount = Int.random(in: 5...9)
        let bushHeight: Float = Float.random(in: 0.28...0.45)
        for _ in 0..<branchCount {
            let theta = Float.random(in: 0...(2 * Float.pi))
            let len = CGFloat.random(in: 0.20...0.35)
            let branch = SCNCylinder(radius: 0.010, height: len)
            branch.materials = [mat]
            let n = SCNNode(geometry: branch)
            // Lay branches mostly horizontal with a slight upward tilt outward.
            let tiltX = Float.random(in: -0.4...(-0.15))
            n.eulerAngles = SCNVector3(tiltX, theta, 0)
            // Position so the inner end is at the bush centre.
            n.position = SCNVector3(
                cos(theta) * Float(len) * 0.4,
                bushHeight * Float.random(in: 0.4...0.9),
                sin(theta) * Float(len) * 0.4
            )
            root.addChildNode(n)
        }
        return root
    }
}
