import Foundation

/// One station on a curated range.
public struct RangeStep: Sendable, Equatable {
    public let distanceMeters: Double
    public let target: TargetKind
    /// Lateral wind in m/s; the sign picks the side (positive pushes right).
    public let crossWindMetersPerSecond: Double

    public init(_ distance: Double, _ target: TargetKind = .olympic, wind: Double = 0) {
        self.distanceMeters = distance
        self.target = target
        self.crossWindMetersPerSecond = wind
    }
}

/// A curated range: a fixed scene and an ordered list of stations that repeats
/// to fill the match. Both clients derive identical stations from the slug
/// alone, so a range needs no seed and travels as one short string.
public struct RangeDefinition: Sendable, Equatable {
    public let pack: PackID
    public let scene: SceneTheme
    public let timeOfDay: TimeOfDay
    public let weather: Weather
    public let steps: [RangeStep]

    public var containsAnimalTargets: Bool { steps.contains { $0.target.isAnimal } }

    public func stations(total: Int) -> [ShotStation] {
        (0..<total).map { index in
            let step = steps[index % steps.count]
            let speed = abs(step.crossWindMetersPerSecond)
            let heading: Double = step.crossWindMetersPerSecond < 0 ? -.pi / 2 : .pi / 2
            return ShotStation(
                distanceMeters: step.distanceMeters,
                target: step.target,
                wind: Wind(headingRadians: heading, speedMetersPerSecond: speed),
                sceneTheme: scene,
                timeOfDay: timeOfDay,
                weather: weather
            )
        }
    }
}

/// The shipped ranges. Distances stay inside the 100...800 yard span the
/// Christmas-tree reticle and the free random ranges already cover.
public enum RangeCatalog {
    public static let yard = 0.9144
    public static let distanceBounds: ClosedRange<Double> = (100 * yard)...(800 * yard)

    private static func yards(_ y: Double, _ target: TargetKind = .olympic, wind: Double = 0) -> RangeStep {
        RangeStep(y * yard, target, wind: wind)
    }

    public static func definition(for pack: PackID) -> RangeDefinition? {
        switch pack {
        case .ladder:
            // Calm morning, eight rungs from 100 to 800 yards: learn each hold.
            return RangeDefinition(pack: pack, scene: .alpineMeadow, timeOfDay: .noon, weather: .clear,
                                   steps: [100, 200, 300, 400, 500, 600, 700, 800].map { yards($0) })
        case .crosswind:
            // One distance, wind swinging both ways and building.
            return RangeDefinition(pack: pack, scene: .coastalBluff, timeOfDay: .noon, weather: .clear,
                                   steps: [
                                    yards(400, wind: 1.5), yards(400, wind: -2.0), yards(400, wind: 3.0),
                                    yards(400, wind: -3.5), yards(400, wind: 4.5), yards(400, wind: -5.0),
                                   ])
        case .steelrun:
            // A hanging plate every shot, walking back from 200 to 700 yards.
            return RangeDefinition(pack: pack, scene: .desertCanyon, timeOfDay: .noon, weather: .clear,
                                   steps: [
                                    yards(200, .steelPlate, wind: 0.5), yards(300, .steelPlate, wind: -1.0),
                                    yards(400, .steelPlate, wind: 1.5), yards(500, .steelPlate, wind: -2.0),
                                    yards(600, .steelPlate, wind: 2.5), yards(700, .steelPlate, wind: -3.0),
                                   ])
        case .nightfall:
            // Forest after dark, light air, four distances.
            return RangeDefinition(pack: pack, scene: .forestClearing, timeOfDay: .night, weather: .clear,
                                   steps: [
                                    yards(150, wind: 0.5), yards(300, wind: -1.0),
                                    yards(450, wind: 1.0), yards(600, wind: -1.5),
                                   ])
        case .stocks, .tracers:
            return nil
        }
    }

    public static func definition(slug: String?) -> RangeDefinition? {
        slug.flatMap(PackID.init(rawValue:)).flatMap(definition(for:))
    }
}
