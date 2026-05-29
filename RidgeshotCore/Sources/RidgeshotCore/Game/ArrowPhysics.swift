import Foundation
import simd

/// 3D ballistic arrow simulation: gravity + a constant wind force.
/// Sights are pre-zeroed for the corresponding pin distance with no wind, so
/// the player corrects by choosing the right pin (vertical) and reading the wind (horizontal).
public enum ArrowPhysics {

    /// Game-tuned arrow launch speed, m/s.
    ///
    /// Real compound bows shoot 280–340 fps (85–104 m/s) which is so fast that
    /// the arc is nearly flat at game-scale distances (5cm rise/fall at 20 yd).
    /// We slow it to ~180 fps (55 m/s) for two reasons:
    ///   1. The trajectory reads as an actual arrow flight — peaks ~33 cm at
    ///      20 yd, ~1 m at 50 yd. Visibly "up then down."
    ///   2. The drop differential between pin zeros (20→30, 30→40, 40→50) in
    ///      screen-pts at typical target distances ≈ the 30pt SightView pin
    ///      spacing. So aiming the midpoint between two pins lands the arrow
    ///      at the midpoint distance — which matches how a player thinks about
    ///      compound bow sights.
    /// 88 m/s ≈ 290 fps — middle of the modern compound-bow speed range (IBO
    /// ratings span 280–360 fps). This matches the 290-fps line on standard
    /// arrow-drop charts: ~2.6" drop at 25yd with a 20yd zero, ~31" drop at
    /// 50yd with a 20yd zero. Going slower (e.g. 55 m/s) produces 2+ meters
    /// of drop at 50yd which doesn't match any real bow.
    public static let launchSpeed: Double = 88.0
    /// Acceleration of gravity, m/s².
    public static let gravity: Double = 9.81
    /// Per-pin sight zero in yards. Five pins is a standard compound-bow setup
    /// and covers the full range of stations the deterministic generator
    /// produces (18m–55m ≈ 20–60yd).
    public static let pinDistancesYards: [Int] = [20, 30, 40, 50, 60]

    /// Fraction of wind velocity an arrow "picks up" over its time of flight.
    /// 0.30 = the arrow drifts at ~30% of the wind speed times time-of-flight,
    /// which produces realistic field-archery drift: ~10 cm at 20 yd in a 5 mph cross.
    public static let windDragFactor: Double = 0.30

    /// Compute the hit point on the target plane (origin = bullseye).
    ///
    /// CONTINUOUS BOW ANGLE MODEL. The bow's calibration baseline is
    /// the 40yd pin (centre pin). aim.y on the target plane offsets the
    /// bow's pitch continuously — each meter of aim.y at distance d
    /// corresponds to 1/d radians of bow tilt. No discrete pin snapping;
    /// no chosen-pin parameter affects the trajectory.
    ///
    /// Derivation: bow_pitch = (g/2v²)·40yd_m + aim.y / d. Arrow's
    /// vertical position at target = bow_pitch·d − (g/2v²)·d² =
    /// aim.y + (g/2v²)·d·(40yd_m − d).
    ///
    /// This means at 40yd target, hit.y = aim.y (pin position = arrow
    /// position exactly). At other distances, the player must drag aim
    /// to align an appropriate pin — each 1 pin-step of drag changes
    /// the implied bow angle by anglePerStep, matching real-bow
    /// calibration. Wrong pin alignment = arrow misses by the drop
    /// differential, EXACTLY where the pin shows on screen.
    ///
    /// Pins on screen are visual references for "how much to drag"
    /// based on distance. No auto-pin-snapping means the trajectory
    /// always matches the visible pin location.
    public static func computeHit(
        aimOffset: AimOffset,
        chosenPinYards: Int,
        targetDistanceMeters: Double,
        wind: Wind
    ) -> HitPoint {
        _ = chosenPinYards   // ignored — continuous model uses fixed baseline

        let middlePinDist = 40.0 * 0.9144   // 40yd in metres = baseline
        let coeff = gravity / (2 * launchSpeed * launchSpeed)

        // Distance compensation: how much the arrow rises (positive) or
        // drops (negative) at the target relative to the bullseye when
        // aim.y = 0 (no drag). For 40yd target: 0. For 30yd target:
        // arrow goes ~16cm HIGH (bow over-pitched for closer target).
        // For 50yd: arrow goes LOW.
        let distanceCompensation = coeff * targetDistanceMeters * (middlePinDist - targetDistanceMeters)

        let timeOfFlight = targetDistanceMeters / launchSpeed
        let lateralDrift = wind.lateralComponent * windDragFactor * timeOfFlight
        let headDragDrop = max(0, wind.headOnComponent) * windDragFactor * 0.25 * timeOfFlight

        let x = aimOffset.xMeters + lateralDrift
        let y = aimOffset.yMeters + distanceCompensation - headDragDrop
        return HitPoint(xMeters: x, yMeters: y)
    }

    /// Step-wise trajectory for animating the arrow flight. Returns N points from muzzle to impact.
    /// Useful for SceneKit to render a streak. Coordinates are in archer space:
    /// - x = right
    /// - y = up
    /// - z = forward (away from shooter, negative)
    public static func trajectory(
        aimOffset: AimOffset,
        chosenPinYards: Int,
        targetDistanceMeters: Double,
        wind: Wind,
        samples: Int = 32
    ) -> [SIMD3<Float>] {
        let hit = computeHit(
            aimOffset: aimOffset,
            chosenPinYards: chosenPinYards,
            targetDistanceMeters: targetDistanceMeters,
            wind: wind
        )
        let totalTime = max(0.01, targetDistanceMeters / launchSpeed)

        // Parabolic arc that lands EXACTLY at the computed hit point. y starts at 0
        // (muzzle = bullseye height in this trajectory frame) and ends at hit.y. We
        // back-solve the muzzle vertical velocity so y(totalTime) == hit.y under -g/2*t².
        //   y(t) = vMuzzleY*t - 0.5*g*t²
        //   hit.y = vMuzzleY*totalTime - 0.5*g*totalTime²
        //   vMuzzleY = hit.y/totalTime + 0.5*g*totalTime
        let muzzleVerticalVelocity = hit.yMeters / totalTime + 0.5 * gravity * totalTime
        let muzzleHorizontalSpeed = launchSpeed

        var points: [SIMD3<Float>] = []
        points.reserveCapacity(samples)
        for i in 0..<samples {
            let t = Double(i) / Double(samples - 1) * totalTime
            // x linearly interpolates from muzzle (0) to hit.x. (Wind drift was already
            // baked into hit.x by computeHit.)
            let xLateral = hit.xMeters * (t / totalTime)
            let yVertical = muzzleVerticalVelocity * t - 0.5 * gravity * t * t
            let zForward = -muzzleHorizontalSpeed * t
            points.append(SIMD3<Float>(Float(xLateral), Float(yVertical), Float(zForward)))
        }
        // Force final point to be exact (defends against float drift).
        let finalPoint = SIMD3<Float>(Float(hit.xMeters), Float(hit.yMeters), Float(-targetDistanceMeters))
        if !points.isEmpty {
            points[points.count - 1] = finalPoint
        }
        return points
    }
}
