import SceneKit
import UIKit
import simd

/// Real 3D low-poly mountain peaks. Each peak is a thin extruded triangle (silhouette)
/// — three vertices, two-sided. This gives Alto-style chunky shapes against the sky
/// instead of billboard PNGs.
enum MountainMaker {

    static func peakNode(height: CGFloat, baseWidth: CGFloat, color: UIColor, snowLine: CGFloat = 0.65) -> SCNNode {
        // The base extends BELOW y=0 by buffer meters so it merges with the ground plane
        // — no more floating peaks.
        let baseBuffer: CGFloat = 4
        let path = UIBezierPath()
        path.move(to: CGPoint(x: -baseWidth / 2, y: -baseBuffer))
        path.addLine(to: CGPoint(x: -baseWidth / 2, y: 0))

        let apexX = CGFloat.random(in: -baseWidth * 0.18 ... baseWidth * 0.18)
        // Optional foothill ridge before the main peak for shape interest.
        if Bool.random() {
            let ridgeX = -baseWidth * 0.18 + CGFloat.random(in: -0.1...0.1) * baseWidth
            path.addLine(to: CGPoint(x: ridgeX, y: height * 0.55))
        }
        path.addLine(to: CGPoint(x: apexX, y: height))
        if Bool.random() {
            let ridgeX = apexX + baseWidth * 0.18
            path.addLine(to: CGPoint(x: ridgeX, y: height * 0.72))
        }
        path.addLine(to: CGPoint(x: baseWidth / 2, y: 0))
        path.addLine(to: CGPoint(x: baseWidth / 2, y: -baseBuffer))
        path.close()

        let shape = SCNShape(path: path, extrusionDepth: 4)
        shape.chamferRadius = 0
        let mat = SCNMaterial()
        mat.lightingModel = .lambert
        mat.diffuse.contents = color
        mat.isDoubleSided = true
        shape.materials = [mat]

        let node = SCNNode(geometry: shape)
        node.eulerAngles.y = Float.random(in: -0.15...0.15)

        // Snow cap — a smaller white triangle stuck on top of the peak.
        if height > 25 {
            let snowH = height * (1 - snowLine)
            let snowW = baseWidth * (1 - snowLine) * 0.8
            let snowPath = UIBezierPath()
            snowPath.move(to: CGPoint(x: -snowW / 2, y: 0))
            snowPath.addLine(to: CGPoint(x: CGFloat.random(in: -0.15...0.15) * snowW, y: snowH))
            snowPath.addLine(to: CGPoint(x: snowW / 2, y: 0))
            snowPath.close()
            let snowShape = SCNShape(path: snowPath, extrusionDepth: 4.1)
            snowShape.chamferRadius = 0
            let snowMat = SCNMaterial()
            snowMat.lightingModel = .lambert
            snowMat.diffuse.contents = UIColor(white: 0.96, alpha: 1)
            snowMat.isDoubleSided = true
            snowShape.materials = [snowMat]
            let snowNode = SCNNode(geometry: snowShape)
            snowNode.position = SCNVector3(Float(apexX), Float(height * snowLine), 0.02)
            node.addChildNode(snowNode)
        }
        return node
    }
}
