import SceneKit
import UIKit
import simd
import RidgeshotCore

/// A dense field of cross-quad grass blades, each leaning in the wind direction by an
/// amount proportional to wind speed. Generated as a single SCNGeometry so thousands
/// of blades render in one draw call.
///
/// Cross-quad = two perpendicular textured planes meeting at the same root; reads as
/// volumetric grass from any angle.
enum GrassField {

    /// Build a grass node with blades sprinkled across a region in front of the camera.
    /// Wind direction (heading radians, blowing toward) bends each blade.
    static func make(
        palette: Palette,
        wind: Wind,
        rangeMeters: Float,
        // 14 000 was the dominant cost in MarksmanScene.decorate — for
        // each blade we ran a Float.random sampler, a sin/cos pair, and
        // appended 3 vertices + 3 indices to growing arrays, all on the
        // main thread inside the cold-start critical path. At the chosen
        // radius-squared distribution the foreground was already saturated
        // by ~6 000 blades and the difference past ~8 000 is invisible —
        // the back half of the field is far enough that even thousands of
        // extra blades read as a single carpet pixel. 6 000 cuts the cost
        // by 57 % with no perceptible visual loss.
        bladeCount: Int = 6000
    ) -> SCNNode {
        let root = SCNNode()
        let geometry = buildBladeGeometry(palette: palette, wind: wind, bladeCount: bladeCount, range: rangeMeters)
        let node = SCNNode(geometry: geometry)
        node.castsShadow = false

        // Per-vertex shader sway: tops of blades wiggle in the wind direction while
        // bases stay planted. No node rotation = no floating blades.
        let windX = Float(cos(wind.headingRadians)) * Float(min(0.05, wind.speedMetersPerSecond / 35))
        let windZ = Float(sin(wind.headingRadians)) * Float(min(0.05, wind.speedMetersPerSecond / 35))
        let gust = Float(0.6 + min(2.0, wind.speedMetersPerSecond / 5))    // gust frequency Hz
        let modifier = """
        float t = u_time * \(gust);
        // Only displace the top half of each blade. Base verts (y near 0) stay still.
        float lift = clamp(_geometry.position.y / 0.18, 0.0, 1.0);
        float phase = _geometry.position.x * 1.7 + _geometry.position.z * 1.3;
        float wave = sin(t + phase);
        _geometry.position.x += \(windX) * lift * wave;
        _geometry.position.z += \(windZ) * lift * wave;
        """
        geometry.shaderModifiers = [.geometry: modifier]

        root.addChildNode(node)
        return root
    }

    /// Construct a single SCNGeometry containing all the blade vertices.
    private static func buildBladeGeometry(
        palette: Palette,
        wind: Wind,
        bladeCount: Int,
        range: Float
    ) -> SCNGeometry {
        // Static wind bend (each blade leans toward where the wind is going).
        let bendAmount: Float = Float(min(0.25, wind.speedMetersPerSecond / 18))
        let windX = Float(cos(wind.headingRadians)) * bendAmount
        let windZ = Float(sin(wind.headingRadians)) * bendAmount

        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        positions.reserveCapacity(bladeCount * 4)
        indices.reserveCapacity(bladeCount * 6)

        var rng = SystemRandomNumberGenerator()
        for _ in 0..<bladeCount {
            // Scatter in a disk in front of the player. Theta points "downrange"
            // (sin(θ) < 0 means -z, ie forward). Range bounds must be ascending
            // for Float.random(in:) — Swift traps if lower > upper.
            //
            // Bias the radius distribution toward CLOSER blades (squared sample)
            // so the carpet looks fuller in the foreground where the player is
            // actually looking. Far blades are visually tiny anyway.
            let u = Float.random(in: 0..<1, using: &rng)
            let radius = u * u * range
            let theta = Float.random(in: -2 * Float.pi / 3 ... -Float.pi / 3, using: &rng)
            let x = radius * cos(theta)
            let z = radius * sin(theta)
            // Skip blades that would be inside the shooting lane very close to the camera.
            // (Lane: |x|<0.8 and z>-3 — clear muzzle area)
            if abs(x) < 0.8 && z > -3 { continue }
            let h = Float.random(in: 0.18...0.34, using: &rng)
            let w = Float.random(in: 0.028...0.050, using: &rng)
            let lean = Float.random(in: 0.6...1.2, using: &rng)
            let topX = x + windX * h * lean
            let topZ = z + windZ * h * lean
            let baseIndex = UInt32(positions.count)

            // Triangular blade — wider at base, narrowing to a SINGLE POINT at the tip.
            // Looks like real grass instead of flat-tipped paper strips.
            // 3 vertices per blade: base-left, base-right, pointed tip.
            positions.append(SIMD3<Float>(x - w/2, 0, z))            // base-left
            positions.append(SIMD3<Float>(x + w/2, 0, z))            // base-right
            positions.append(SIMD3<Float>(topX, h, topZ))             // pointed tip
            // Single triangle (geometry is double-sided via material setting).
            indices.append(contentsOf: [
                baseIndex, baseIndex + 1, baseIndex + 2
            ])
        }

        // Empty-field safety: SCNGeometry with zero vertices crashes the renderer.
        if positions.isEmpty {
            positions = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(0, 0, 0), SIMD3<Float>(0, 0, 0)]
            indices = [0, 1, 2]
        }
        let vertexSource = SCNGeometrySource(vertices: positions.map { SCNVector3($0.x, $0.y, $0.z) })
        let element = SCNGeometryElement(
            indices: indices,
            primitiveType: .triangles
        )
        let geom = SCNGeometry(sources: [vertexSource], elements: [element])
        let mat = SCNMaterial()
        mat.lightingModel = .lambert
        mat.diffuse.contents = palette.grassFar  // slightly darker than the ground plane for contrast
        mat.isDoubleSided = true
        geom.materials = [mat]
        return geom
    }
}
