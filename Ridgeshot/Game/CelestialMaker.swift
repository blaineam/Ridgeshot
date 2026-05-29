import SceneKit
import UIKit
import RidgeshotCore

enum CelestialMaker {

    /// Add a moon + a scatter of stars high in the sky. Only used for night scenes.
    static func nightSky(distance: Float) -> SCNNode {
        let root = SCNNode()

        // Moon — a bright constant disc far behind the target.
        let moonRadius: CGFloat = 6
        let moon = SCNSphere(radius: moonRadius)
        moon.segmentCount = 24
        let moonMat = SCNMaterial()
        moonMat.lightingModel = .constant
        moonMat.diffuse.contents = UIColor(red: 0.98, green: 0.96, blue: 0.86, alpha: 1)
        moon.materials = [moonMat]
        let moonNode = SCNNode(geometry: moon)
        moonNode.position = SCNVector3(-30, 70, -200)
        root.addChildNode(moonNode)

        // Soft moon halo — larger faded sphere.
        let halo = SCNSphere(radius: moonRadius * 2.4)
        halo.segmentCount = 18
        let haloMat = SCNMaterial()
        haloMat.lightingModel = .constant
        haloMat.diffuse.contents = UIColor(white: 1, alpha: 0.18)
        haloMat.blendMode = .add
        halo.materials = [haloMat]
        let haloNode = SCNNode(geometry: halo)
        haloNode.position = moonNode.position
        root.addChildNode(haloNode)

        // Stars — scatter small constant-shaded spheres above the horizon.
        for _ in 0..<140 {
            let r = CGFloat.random(in: 0.10...0.35)
            let star = SCNSphere(radius: r)
            star.segmentCount = 6
            let mat = SCNMaterial()
            mat.lightingModel = .constant
            let brightness: CGFloat = CGFloat.random(in: 0.6...1.0)
            mat.diffuse.contents = UIColor(white: brightness, alpha: 1)
            star.materials = [mat]
            let n = SCNNode(geometry: star)
            // Place on a hemisphere above and beyond the target. Range bounds must
            // be ascending — Swift traps on Float.random(in: lower ... upper) when
            // lower > upper. Use -3π/2 ... -π/2 (i.e., the third + fourth quadrants).
            let theta = Float.random(in: -Float.pi * 3 / 2 ... -Float.pi / 2)
            let phi   = Float.random(in: 0.05...Float.pi/2.5)
            let R: Float = 220
            n.position = SCNVector3(
                R * cos(theta) * cos(phi),
                R * sin(phi) + 20,
                R * sin(theta) * cos(phi)
            )
            root.addChildNode(n)

            // Subtle twinkle for a small fraction of stars.
            if Bool.random() && Bool.random() {
                let dim = SCNAction.fadeOpacity(to: 0.4, duration: CGFloat.random(in: 1.4...2.4))
                let bright = SCNAction.fadeOpacity(to: 1.0, duration: CGFloat.random(in: 1.4...2.4))
                n.runAction(.repeatForever(.sequence([dim, bright])))
            }
        }
        _ = distance
        return root
    }
}
