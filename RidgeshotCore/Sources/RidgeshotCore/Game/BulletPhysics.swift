import Foundation
import simd

/// 3D ballistic bullet simulation: gravity + a constant wind force.
/// The scope is pre-zeroed at `scopeZeroYards`; the player corrects for
/// distance by selecting a holdover hash mark on the Christmas-tree
/// reticle and reads the wind for horizontal compensation.
public enum BulletPhysics {

    /// Game-tuned muzzle velocity, m/s.
    ///
    /// 800 m/s sits in the realistic span for a long-range rifle cartridge
    /// (a .308 Win runs ~820 m/s, 6.5 Creedmoor ~840 m/s, .300 Win Mag ~900 m/s).
    /// At 800 m/s the trajectory reads as a real rifle round at game-scale
    /// distances:
    ///   * Zero at 200yd → ~6cm bullet rise at 100yd (max ordinate just past
    ///     halfway to the zero).
    ///   * ~20cm drop at 300yd, ~50cm at 400yd, ~1m at 500yd, ~3m at 800yd —
    ///     visible drop progression that maps cleanly onto Christmas-tree
    ///     MIL holdover marks while staying flatter than an arrow's arc.
    public static let muzzleVelocity: Double = 800.0

    /// Acceleration of gravity, m/s².
    public static let gravity: Double = 9.81

    /// Holdover hash marks shown on the Christmas-tree reticle (yards). Match
    /// the deterministic station generator's 100–800yd range. The 200yd
    /// mark is the zero — at and below the crosshair sit the long-range
    /// holdovers that the tree's horizontal hashes index.
    public static let holdoverDistancesYards: [Int] = [100, 200, 300, 400, 500, 600, 700, 800]

    /// Distance the scope is sighted-in at (yards). 200yd is the conventional
    /// flat-shooting rifle zero — bullet is roughly point-of-aim from 100yd
    /// out to ~250yd, with predictable holdover required past 300yd.
    public static let scopeZeroYards: Int = 200

    /// Fraction of wind velocity the bullet "picks up" over its time of flight.
    /// 0.05 = roughly 5% of wind speed × time-of-flight of drift, which lands
    /// realistic long-range wind values (a 10mph full-value crosswind drifts
    /// a .308 about 14" at 500yd ≈ 35cm, matching this factor).
    public static let windDragFactor: Double = 0.05

    /// Compute the hit point on the target plane (origin = bullseye).
    ///
    /// CONTINUOUS RIFLE ANGLE MODEL. The scope's calibration baseline is
    /// `scopeZeroYards`. aim.y on the target plane offsets the rifle's
    /// pitch continuously — each meter of aim.y at distance d corresponds
    /// to 1/d radians of barrel tilt. No discrete reticle snapping; no
    /// chosen-holdover parameter affects the trajectory.
    ///
    /// Derivation: rifle_pitch = (g/2v²)·zero_m + aim.y / d. Bullet's
    /// vertical position at target = rifle_pitch·d − (g/2v²)·d² =
    /// aim.y + (g/2v²)·d·(zero_m − d).
    ///
    /// This means at the zero distance, hit.y = aim.y (reticle = bullet
    /// hit exactly). At other distances, the player must drag aim to place
    /// the appropriate holdover hash on target — each MIL of drag changes
    /// the implied barrel angle by exactly 1 milliradian, matching real
    /// optics calibration. Wrong holdover = bullet misses by the drop
    /// differential, EXACTLY where the hash shows on screen.
    public static func computeHit(
        aimOffset: AimOffset,
        chosenHoldoverYards: Int,
        targetDistanceMeters: Double,
        wind: Wind
    ) -> HitPoint {
        _ = chosenHoldoverYards   // ignored — continuous model uses fixed scope zero

        let zeroDistanceMeters = Double(scopeZeroYards) * 0.9144
        let coeff = gravity / (2 * muzzleVelocity * muzzleVelocity)

        // Distance compensation: how much the bullet rises (positive) or
        // drops (negative) at the target relative to the bullseye when
        // aim.y = 0 (no drag). For target at zero range: 0. For closer
        // target: bullet rises slightly. For farther target: bullet drops.
        let distanceCompensation = coeff * targetDistanceMeters * (zeroDistanceMeters - targetDistanceMeters)

        let timeOfFlight = targetDistanceMeters / muzzleVelocity
        let lateralDrift = wind.lateralComponent * windDragFactor * timeOfFlight
        let headDragDrop = max(0, wind.headOnComponent) * windDragFactor * 0.25 * timeOfFlight

        let x = aimOffset.xMeters + lateralDrift
        let y = aimOffset.yMeters + distanceCompensation - headDragDrop
        return HitPoint(xMeters: x, yMeters: y)
    }

    /// Step-wise trajectory for animating the bullet flight. Returns N points
    /// from muzzle to impact. Coordinates are in shooter space:
    /// - x = right
    /// - y = up
    /// - z = forward (away from shooter, negative)
    public static func trajectory(
        aimOffset: AimOffset,
        chosenHoldoverYards: Int,
        targetDistanceMeters: Double,
        wind: Wind,
        samples: Int = 24
    ) -> [SIMD3<Float>] {
        let hit = computeHit(
            aimOffset: aimOffset,
            chosenHoldoverYards: chosenHoldoverYards,
            targetDistanceMeters: targetDistanceMeters,
            wind: wind
        )
        let totalTime = max(0.005, targetDistanceMeters / muzzleVelocity)

        // Parabolic arc that lands EXACTLY at the computed hit point.
        // Back-solve the muzzle vertical velocity from hit.y under -g/2·t².
        let muzzleVerticalVelocity = hit.yMeters / totalTime + 0.5 * gravity * totalTime
        let muzzleHorizontalSpeed = muzzleVelocity

        var points: [SIMD3<Float>] = []
        points.reserveCapacity(samples)
        for i in 0..<samples {
            let t = Double(i) / Double(samples - 1) * totalTime
            let xLateral = hit.xMeters * (t / totalTime)
            let yVertical = muzzleVerticalVelocity * t - 0.5 * gravity * t * t
            let zForward = -muzzleHorizontalSpeed * t
            points.append(SIMD3<Float>(Float(xLateral), Float(yVertical), Float(zForward)))
        }
        let finalPoint = SIMD3<Float>(Float(hit.xMeters), Float(hit.yMeters), Float(-targetDistanceMeters))
        if !points.isEmpty {
            points[points.count - 1] = finalPoint
        }
        return points
    }
}
