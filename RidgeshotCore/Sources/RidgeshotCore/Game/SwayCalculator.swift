import Foundation
import simd

/// Generates the bow-sight sway pattern as the shooter holds at full draw.
///
/// Two-stage model:
/// 1. A damped 2D random walk centred near the player's aim point.
/// 2. **Sporadic muscle jerks** — Poisson-distributed kicks whose rate and magnitude
///    grow with hold time. This is what makes the reticle visibly jerk around the
///    longer you hold, the way a real shooter's arms tremble under load.
public final class SwayCalculator {
    private var rng: SystemRandomNumberGenerator
    private var velocity: SIMD2<Double> = .zero
    private var position: SIMD2<Double> = .zero
    /// Where the restoring spring is pulling toward. Picked once per shot in
    /// `reset()`, intentionally OFFSET from (0,0) so the sway never has a
    /// predictable "passes through bullseye" oscillation a player could time.
    private var anchor: SIMD2<Double> = .zero
    private let config: DrawConfig
    private var timeSinceLastJerk: Double = 0

    public init(config: DrawConfig = .default) {
        self.config = config
        self.rng = SystemRandomNumberGenerator()
    }

    /// Current 2D offset on the target plane in meters. Reads the running
    /// `position` so callers can sample the post-reset starting offset
    /// (= the per-shot anchor) without waiting for the first `step()` —
    /// which is what fixes the "instant tap-release = bullseye" bug.
    public var currentOffset: SIMD2<Double> { position }

    public func reset() {
        velocity = .zero
        // Pick a NEW random anchor per shot, biased away from origin. This is
        // the "instant tap-release" penalty — without the random offset,
        // releasing the bow before the player has even started aiming would
        // always score a bullseye (pin sits on screen centre, sway = 0,
        // arrow lands at exactly 0). With a 6-12 cm offset on the target
        // plane, instant releases land in the 7-8 ring instead.
        //
        // The player sees this as: the moment the sight zooms in at full
        // draw, the bullseye is OFFSET from screen centre — they have to
        // drag the bow to bring the pin onto the bullseye before releasing.
        // This is exactly how aiming a real compound bow works (you have to
        // settle the pin on target, not just yank-and-release).
        // Per-shot anchor pulled from a 4-8cm circle on the target plane.
        // Cut in half from 8-15cm because the user reported the game
        // felt unfair: pin moved between the moment they aimed and the
        // moment their finger reached "release" (human reaction time
        // ~150-200ms is unavoidable). Smaller anchor = smaller absolute
        // miss for a given reaction-time gap.
        let mag = Double.random(in: 0.04...0.08, using: &rng)
        let theta = Double.random(in: 0..<(2 * .pi), using: &rng)
        anchor = SIMD2<Double>(x: mag * cos(theta), y: mag * sin(theta))
        // Start position AT the anchor so instant releases land here.
        position = anchor
        timeSinceLastJerk = 0
    }

    /// Step the sway forward by `dt` seconds given current hold duration.
    /// Returns current 2D offset in meters on the target plane.
    public func step(dt: Double, holdSeconds: Double) -> SIMD2<Double> {
        // Fatigue ramp: 0 → 1 as hold approaches overdraw, then >1 past it.
        let normalized = holdSeconds / config.holdToOverdraw
        let fatigue = normalized < 1 ? normalized : (1 + (normalized - 1) * 3.0)

        // Amplitude of the random walk.
        let amplitude = config.baseSwayRadiusMeters
            + fatigue * config.swayGrowthPerSecond * holdSeconds
        // Spring stiffness weakens with fatigue — the reticle wanders further before pulling back.
        let stiffness = max(0.3, 2.4 - fatigue * 2.0)
        let damping: Double = 1.0

        // Continuous Brownian motion — toned down so the pin trembles a couple
        // of pixels, doesn't fly across the screen.
        let impulse = SIMD2<Double>(
            x: gaussian() * amplitude * 1.5,
            y: gaussian() * amplitude * 1.5
        )

        // Sporadic muscle jerk — kept rare and small so the player can
        // PREDICT sway by watching it oscillate smoothly. Previously the
        // jerks were frequent + large, making sway look random and
        // unfair to time. Now: base rate 0.05/sec at zero fatigue (one
        // jerk every ~20s), scaling up to 0.5/sec at overdraw.
        timeSinceLastJerk += dt
        let jerkRate = 0.05 + fatigue * 0.45
        let jerkProbability = 1 - exp(-jerkRate * dt)
        var jerkImpulse = SIMD2<Double>.zero
        if Double.random(in: 0..<1, using: &rng) < jerkProbability {
            let theta = Double.random(in: 0..<(2 * .pi), using: &rng)
            // Half the magnitude of before — was amplitude * (2.0 + ...).
            let magnitude = amplitude * (1.0 + fatigue * 3.0)
            jerkImpulse = SIMD2<Double>(x: magnitude * cos(theta),
                                          y: magnitude * sin(theta))
            timeSinceLastJerk = 0
        }

        // Spring pulls toward the per-shot anchor, NOT toward (0,0). With a
        // non-zero anchor the position never settles at the bullseye on its
        // own — the player has to drag the bow to compensate the offset.
        let restoring = (anchor - position) * stiffness
        let drag = -velocity * damping

        velocity += (restoring + drag + impulse + jerkImpulse) * dt
        position += velocity * dt

        // Generous clamp — past overdraw the reticle can wander wide.
        let maxOffset = max(amplitude * 4.0, 0.6)
        let mag = simd_length(position)
        if mag > maxOffset {
            position = position / mag * maxOffset
        }
        return position
    }

    private func gaussian() -> Double {
        var u1 = Double.random(in: 0..<1, using: &rng)
        let u2 = Double.random(in: 0..<1, using: &rng)
        if u1 < 1e-9 { u1 = 1e-9 }
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
