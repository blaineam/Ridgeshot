import Foundation

/// Stage in the shot cycle.
public enum ShotStage: Equatable, Sendable {
    case idle
    case raising(power: Double)        // 0…1 as the rifle is being shouldered
    case holding(holdSeconds: Double) // at full settle, hold timer accumulating
    case fired
    case overheld                      // held too long, shot fouled — auto-release with heavy sway
}

public struct ShotConfig: Sendable {
    /// Seconds from press until full draw is reached.
    public let aimRampDuration: Double
    /// Seconds at full draw before fatigue & sway grow uncontrollable.
    public let holdToOverheld: Double
    /// Sway radius (meters on target plane) at full draw, before fatigue scaling.
    public let baseSwayRadiusMeters: Double
    /// How quickly sway radius grows with hold time, per second.
    public let swayGrowthPerSecond: Double

    public init(
        aimRampDuration: Double = 0.3,              // immediate snap into aim mode
        // 9.0s before overdraw kicks in. Long-range shooters need time to
        // settle the reticle, read the wind, and break the shot — the
        // previous 6 s window cut off the natural rhythm of holding for a
        // calm respiration pause. Fatigue still ramps sway after this
        // point, so the player isn't gifted a stable forever-hold.
        holdToOverheld: Double = 9.0,
        // Halved from 2.5cm. The pin still trembles visibly at hold=0 but
        // the absolute movement during the player's reaction window is
        // small enough that a well-timed release reliably hits where the
        // pin was perceived.
        baseSwayRadiusMeters: Double = 0.012,
        // Halved from 8cm/sec → 4cm/sec. After 1s hold ~6cm amplitude;
        // after 2s ~10cm; past overdraw the 3× fatigue still makes it go
        // wild. The user complained sway grew too fast vs reaction time
        // and now the game is fair without making sway invisible.
        swayGrowthPerSecond: Double = 0.040
    ) {
        self.aimRampDuration = aimRampDuration
        self.holdToOverheld = holdToOverheld
        self.baseSwayRadiusMeters = baseSwayRadiusMeters
        self.swayGrowthPerSecond = swayGrowthPerSecond
    }

    public static let `default` = ShotConfig()
}
