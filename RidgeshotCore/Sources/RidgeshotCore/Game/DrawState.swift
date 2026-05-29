import Foundation

/// Stage in the shot cycle.
public enum DrawStage: Equatable, Sendable {
    case idle
    case drawing(power: Double)        // 0…1 as bow is being drawn
    case fullDraw(holdSeconds: Double) // at full draw, hold timer accumulating
    case released
    case overdraw                      // held too long, shot fouled — auto-release with heavy sway
}

public struct DrawConfig: Sendable {
    /// Seconds from press until full draw is reached.
    public let drawDuration: Double
    /// Seconds at full draw before fatigue & sway grow uncontrollable.
    public let holdToOverdraw: Double
    /// Sway radius (meters on target plane) at full draw, before fatigue scaling.
    public let baseSwayRadiusMeters: Double
    /// How quickly sway radius grows with hold time, per second.
    public let swayGrowthPerSecond: Double

    public init(
        drawDuration: Double = 0.3,              // immediate snap into aim mode
        // 6.0s before overdraw kicks in. Gives the player a steady window
        // before fatigue amplifies sway.
        holdToOverdraw: Double = 6.0,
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
        self.drawDuration = drawDuration
        self.holdToOverdraw = holdToOverdraw
        self.baseSwayRadiusMeters = baseSwayRadiusMeters
        self.swayGrowthPerSecond = swayGrowthPerSecond
    }

    public static let `default` = DrawConfig()
}
