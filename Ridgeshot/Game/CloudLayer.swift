import SceneKit
import UIKit
import simd
import RidgeshotCore

/// Stylized low-poly clouds. Each cloud is a clump of overlapping spheres on a single
/// plane in the sky, drifting with the wind direction.
enum CloudLayer {

    static func make(palette: Palette, wind: Wind, anchorY: Float, timeOfDay: TimeOfDay) -> SCNNode {
        // Clouds tint to time-of-day — pink/peach at sunrise & sunset, white at noon,
        // dark grey + low opacity at night.
        let cloudColor: UIColor
        let cloudOpacity: CGFloat
        switch timeOfDay {
        case .noon:
            cloudColor = UIColor(white: 0.98, alpha: 1); cloudOpacity = 1.0
        case .sunrise:
            cloudColor = UIColor(red: 1.0, green: 0.85, blue: 0.78, alpha: 1); cloudOpacity = 0.95
        case .sunset:
            cloudColor = UIColor(red: 1.0, green: 0.70, blue: 0.62, alpha: 1); cloudOpacity = 0.95
        case .night:
            cloudColor = UIColor(red: 0.32, green: 0.34, blue: 0.45, alpha: 1); cloudOpacity = 0.45
        }
        let root = SCNNode()
        let cloudCount = 12
        for i in 0..<cloudCount {
            let cloud = makeCloud(color: cloudColor, opacity: cloudOpacity)
            // Spread clouds across the sky in a wide arc above and beyond the target.
            let angle = Float(i) / Float(cloudCount) * 2 * Float.pi
            let radius: Float = 150 + Float.random(in: -40...40)
            let x = radius * cos(angle)
            let z = -radius * (0.5 + Float.random(in: 0...0.5))   // mostly forward
            let y = anchorY + Float.random(in: -10...18)
            cloud.position = SCNVector3(x, y, z)
            let scale = Float.random(in: 0.8...1.6)
            cloud.scale = SCNVector3(scale, scale, scale)
            root.addChildNode(cloud)

            // Slow drift in wind direction.
            let driftDuration = max(35.0, 90.0 - wind.speedMetersPerSecond * 4)
            let dx = CGFloat(cos(wind.headingRadians)) * 80
            let dz = CGFloat(sin(wind.headingRadians)) * 80
            let drift = SCNAction.moveBy(x: dx, y: 0, z: dz, duration: driftDuration)
            // Loop with reset (teleport back)
            let reset = SCNAction.moveBy(x: -dx, y: 0, z: -dz, duration: 0)
            cloud.runAction(.repeatForever(.sequence([drift, reset])))
        }
        return root
    }

    private static func makeCloud(color: UIColor = .white, opacity: CGFloat = 1) -> SCNNode {
        let root = SCNNode()
        let lumpCount = Int.random(in: 4...7)
        let mat = SCNMaterial()
        mat.lightingModel = .lambert
        mat.diffuse.contents = color.withAlphaComponent(opacity)
        mat.transparency = opacity
        for _ in 0..<lumpCount {
            let radius = CGFloat.random(in: 2.2...4.0)
            let sphere = SCNSphere(radius: radius)
            sphere.segmentCount = 14
            sphere.materials = [mat]
            let lump = SCNNode(geometry: sphere)
            lump.position = SCNVector3(
                Float.random(in: -3.5...3.5),
                Float.random(in: -0.6...0.8),
                Float.random(in: -1.5...1.5)
            )
            // Flatten slightly so clouds read horizontal.
            lump.scale = SCNVector3(1.0, 0.7, 1.0)
            root.addChildNode(lump)
        }
        return root
    }
}
