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

    /// The yardage hash whose distance is closest to `distanceMeters`.
    /// Used by `ShotEngine` as the default holdover when the player
    /// hasn't tapped one — keeps the BDC compensating for the actual
    /// station distance instead of the 200 yd scope zero.
    public static func nearestHoldoverYards(forDistanceMeters d: Double) -> Int {
        let stationYards = d / 0.9144
        return holdoverDistancesYards.min(by: { lhs, rhs in
            abs(Double(lhs) - stationYards) < abs(Double(rhs) - stationYards)
        }) ?? scopeZeroYards
    }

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
    /// CONTINUOUS-ANGLE MODEL with a FIXED 200 yd scope zero. The rifle
    /// is permanently pre-pitched for the 200 yd zero — the chosen
    /// holdover hash is just *visual metadata* showing the player which
    /// hash they're working off. The Christmas-tree reticle's hash
    /// marks are drawn at the bullet's real drop position for each
    /// distance, so the player's job is to drag the matching hash onto
    /// target — exactly like a real BDC scope, exactly like Pinline's
    /// pin sight.
    ///
    /// Math:
    ///   rifle_pitch = (g / 2v²) · zero_m
    ///   bullet drop at target = (g / 2v²) · d²
    ///   y at target plane = pitch · d − (g / 2v²) · d² + aim.y
    ///                     = aim.y + (g / 2v²) · d · (zero_m − d)
    ///
    /// So at 200 yd, aim.y = 0 (brass dot on target) → hit centre.
    /// At 600 yd, the brass dot sits ABOVE the bullet's impact by the
    /// 200→600 drop differential — the player drags it up so the 600 yd
    /// hash is on target, and the bullet lands where they pointed the
    /// hash. The `chosenHoldoverYards` parameter is recorded in the
    /// Shot for the results screen but is NOT part of the trajectory
    /// math.
    public static func computeHit(
        aimOffset: AimOffset,
        chosenHoldoverYards: Int,
        targetDistanceMeters: Double,
        wind: Wind
    ) -> HitPoint {
        _ = chosenHoldoverYards   // metadata only — fixed 200 yd zero drives the math
        let zeroDistanceMeters = Double(scopeZeroYards) * 0.9144
        let coeff = gravity / (2 * muzzleVelocity * muzzleVelocity)

        // Drop relative to the brass-dot line of sight at the target.
        // Positive for targets closer than zero (bullet rises slightly);
        // negative for farther (bullet drops).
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
