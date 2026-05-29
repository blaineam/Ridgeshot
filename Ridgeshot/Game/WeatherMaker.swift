import SceneKit
import UIKit
import RidgeshotCore

enum WeatherMaker {

    static func node(for weather: Weather, wind: Wind) -> SCNNode? {
        switch weather {
        case .clear: return nil
        case .rain:  return rain(wind: wind)
        case .snow:  return snow(wind: wind)
        }
    }

    private static func rain(wind: Wind) -> SCNNode {
        let particles = SCNParticleSystem()
        particles.emissionDuration = 1
        particles.loops = true
        particles.birthRate = 1500
        particles.particleLifeSpan = 1.2
        particles.particleVelocity = 36
        particles.particleVelocityVariation = 10
        particles.acceleration = SCNVector3(
            Float(wind.lateralComponent) * 0.5,
            -22,
            Float(-wind.headOnComponent) * 0.4
        )
        particles.particleColor = UIColor(red: 0.75, green: 0.85, blue: 1, alpha: 0.6)
        particles.particleColorVariation = SCNVector4(0, 0, 0.05, 0.1)
        particles.particleSize = 0.05
        particles.stretchFactor = 0.5
        particles.blendMode = .additive
        particles.emitterShape = SCNBox(width: 60, height: 0.1, length: 60, chamferRadius: 0)
        particles.birthDirection = .constant
        particles.spreadingAngle = 5

        let node = SCNNode()
        node.addParticleSystem(particles)
        node.position = SCNVector3(0, 24, 0)
        return node
    }

    private static func snow(wind: Wind) -> SCNNode {
        let particles = SCNParticleSystem()
        particles.emissionDuration = 1
        particles.loops = true
        particles.birthRate = 800
        particles.particleLifeSpan = 6.0
        particles.particleVelocity = 1.4
        particles.particleVelocityVariation = 0.6
        particles.acceleration = SCNVector3(
            Float(wind.lateralComponent) * 0.6,
            -1.2,
            Float(-wind.headOnComponent) * 0.5
        )
        particles.particleColor = UIColor.white
        particles.particleColorVariation = SCNVector4(0, 0, 0.02, 0.0)
        particles.particleSize = 0.08
        particles.particleSizeVariation = 0.04
        particles.stretchFactor = 0
        particles.blendMode = .alpha
        particles.emitterShape = SCNBox(width: 80, height: 0.1, length: 80, chamferRadius: 0)

        let node = SCNNode()
        node.addParticleSystem(particles)
        node.position = SCNVector3(0, 28, 0)
        return node
    }
}
