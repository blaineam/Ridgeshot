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
        let total = match.format.endsCount * match.format.shotsPerEnd
        // A curated range pack fixes the stations; no seed involved. An
        // unknown slug (a pack from a newer build) falls back to the random
        // range below rather than failing.
        if let range = RangeCatalog.definition(slug: match.rangePack) {
            return range.stations(total: total)
        }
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
                shotIndex: idx,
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
        shotIndex: Int,
        total: Int,
        theme: SceneTheme,
        timeOfDay: TimeOfDay,
        weather: Weather,
        targetMode: TargetMode,
        rng: inout SeededRNG
    ) -> ShotStation {
        // Distance is FULLY random per shot, drawn across the rifle range:
        // 100yd (91.44m) to 800yd (731.52m). No monotonic progression —
        // every shot could be a close chip or a long bomber, in any order.
        //
        // Distribution: cube-biased toward closer to keep most matches in
        // 100–500yd range with occasional long shots — the Christmas-tree
        // reticle has marks all the way to 800 so the player can still hit
        // the bombers, but the bell of the distribution sits where reading
        // wind and squeezing trigger discipline matters.
        _ = shotIndex
        _ = total
        let t = Double.random(in: 0...1, using: &rng)
        let biased = t * t   // 0…1, bell shifted toward 0
        // Distance range is target-mode-dependent. Bottle blasting at 800 yd
        // would put a 7 cm beer bottle behind hundreds of metres of fog —
        // user fed back that the bottles "are so far in the fog they don't
        // show up so I can't aim at them." Cap bottle stations at 100–300 yd
        // (still a reasonable rifle bottle-shoot) so the bottles read
        // clearly through the haze. All other modes keep the 100–800 yd
        // span — Olympic / steel / animals are large enough to see at full
        // range.
        let maxYardsForMode: Double
        switch targetMode {
        case .bottleBlast:
            maxYardsForMode = 300.0
        case .olympic, .animalsOnly, .steelOnly:
            maxYardsForMode = 800.0
        }
        let distanceYards = 100.0 + biased * (maxYardsForMode - 100.0)
        let distance = distanceYards * 0.9144

        // Target kind selection per mode.
        //   .olympic     — paper Olympic boss for every shot.
        //   .animalsOnly — pure 3D round: cycles whitetail → turkey → boar
        //                  in a deterministic sequence, **two stations per
        //                  animal** so each player shoots the same animal
        //                  twice before the round rotates.
        //   .steelOnly   — AR500 hanging steel plate every shot. Distance
        //                  varies; plate diameter is constant.
        //   .bottleBlast — mixed-size glass bottles on a rail. Smaller
        //                  bottles cycle through with the index so the
        //                  player gets a steady mix of sizes.
        let target: TargetKind
        switch targetMode {
        case .olympic:
            target = .olympic
        case .animalsOnly:
            let animals: [TargetKind] = [.foamWhitetail, .foamTurkey, .foamBoar]
            target = animals[(shotIndex / 2) % animals.count]
        case .steelOnly:
            target = .steelPlate
        case .bottleBlast:
            // Cycle through small → medium → large with small showing
            // twice as often (it's the most rewarding). Pattern of 4:
            // S, M, S, L. Repeat.
            let pattern: [TargetKind] = [.bottleSmall, .bottleMedium, .bottleSmall, .bottleLarge]
            target = pattern[shotIndex % pattern.count]
        }

        // Wind: lateral-only (left or right cross), no head/tail component.
        // Heading = +π/2 means pure right cross (pushes bullet right),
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
