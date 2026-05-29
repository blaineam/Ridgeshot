import Foundation

/// Splitmix64 — small, fast, fine for game-deterministic generation. Not for security.
public struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    public init(seed: UInt64) { self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Builds the deterministic sequence of shooting stations for a match.
/// Given the same `rangeSeed` and `format`, both clients always get identical stations.
public enum RangeBuilder {

    public static func stations(for match: Match) -> [ShotStation] {
        let total = match.format.endsCount * match.format.arrowsPerEnd
        var rng = SeededRNG(seed: match.rangeSeed)

        // Theme, time-of-day and weather are picked ONCE per match. They
        // determine the heavy-to-build scene geometry (trees, grass,
        // mountains, lighting, particle systems) which the renderer only
        // builds at match start — rebuilding mid-match froze the device. The
        // match is "at" this location, at this time, in this weather for its
        // whole duration. Distance, target kind, wind still vary per shot.
        let themes = SceneTheme.allCases
        let theme = themes[Int.random(in: 0..<themes.count, using: &rng)]

        let times: [TimeOfDay] = [.sunrise, .noon, .noon, .sunset, .night]
        let timeOfDay = times[Int.random(in: 0..<times.count, using: &rng)]

        let weatherRoll = Int.random(in: 0..<10, using: &rng)
        let weather: Weather
        switch theme {
        case .desertCanyon:
            weather = (weatherRoll < 9) ? .clear : .rain
        case .coastalBluff:
            weather = (weatherRoll < 7) ? .clear : .rain
        case .alpineMeadow:
            weather = (weatherRoll < 6) ? .clear : (weatherRoll < 8 ? .rain : .snow)
        case .forestClearing:
            weather = (weatherRoll < 7) ? .clear : (weatherRoll < 9 ? .rain : .snow)
        }

        let targetMode = match.targetMode
        return (0..<total).map { idx in
            station(
                arrowIndex: idx,
                total: total,
                theme: theme,
                timeOfDay: timeOfDay,
                weather: weather,
                targetMode: targetMode,
                rng: &rng
            )
        }
    }

    private static func station(
        arrowIndex: Int,
        total: Int,
        theme: SceneTheme,
        timeOfDay: TimeOfDay,
        weather: Weather,
        targetMode: TargetMode,
        rng: inout SeededRNG
    ) -> ShotStation {
        // Distance is FULLY random per shot, drawn from 18m (~20yd) to 50m
        // (~55yd). No monotonic progression — every shot could be a chip
        // close or a long bomber, in any order. The user explicitly asked
        // for more variety; earlier the linear ramp + small jitter felt
        // predictable.
        //
        // Off-pin distances are hittable: the pin's
        // verticalError = (g/2v²)·d·(d−d_pin), which for ±5yd from a pin's
        // zero is ~6cm — landing in the 8-ring on a paper Olympic boss or
        // mid-kill-zone on a 3D animal. The player can also AIM BETWEEN
        // two pins to interpolate (the actual archery skill we want to
        // teach).
        _ = arrowIndex
        _ = total
        let distance = Double.random(in: 18.0...50.0, using: &rng)

        // Target kind.
        //   .olympic     — paper Olympic boss for every shot.
        //   .animalsOnly — pure 3D round: cycles whitetail → turkey → boar in a
        //                  deterministic sequence, **two stations per animal** so
        //                  each player shoots the same animal twice before the
        //                  round rotates.
        let target: TargetKind
        switch targetMode {
        case .olympic:
            target = .olympic
        case .animalsOnly:
            let animals: [TargetKind] = [.foamWhitetail, .foamTurkey, .foamBoar]
            // arrowIndex / 2 → two consecutive stations share an animal.
            // That gives each player one shot per station × 2 stations per
            // animal = the "shoot the same target twice" experience the
            // player expects from a real 3D archery round.
            target = animals[(arrowIndex / 2) % animals.count]
        }

        // Wind: lateral-only (left or right cross), no head/tail component.
        // Heading = +π/2 means pure right cross (pushes arrow right),
        // -π/2 means pure left cross. Coin-flip per shot. Speed 0…5 m/s
        // with cubed bias toward calm.
        let heading: Double = Bool.random(using: &rng) ? .pi / 2 : -.pi / 2
        let raw = Double.random(in: 0...1, using: &rng)
        let speed = raw * raw * raw * 5.0
        let wind = Wind(headingRadians: heading, speedMetersPerSecond: speed)

        // timeOfDay + weather are passed in (locked once per match — see
        // RangeBuilder.stations(for:)). Only distance / target / wind vary
        // per shot.
        return ShotStation(
            distanceMeters: distance,
            target: target,
            wind: wind,
            sceneTheme: theme,
            timeOfDay: timeOfDay,
            weather: weather
        )
    }
}
