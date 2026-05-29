import Foundation

public enum TargetKind: String, Codable, Sendable, CaseIterable {
    case olympic         // Standard 122 cm 10-ring boss
    case foamWhitetail   // 3D animal, whitetail deer
    case foamElk         // 3D animal, bull elk
    case foamTurkey      // 3D animal, wild turkey (bipedal, fanned tail)
    case foamBoar        // 3D animal, wild boar (low, tusked)

    public var displayName: String {
        switch self {
        case .olympic: return "Olympic 10-ring"
        case .foamWhitetail: return "Whitetail Deer"
        case .foamElk: return "Bull Elk"
        case .foamTurkey: return "Wild Turkey"
        case .foamBoar: return "Wild Boar"
        }
    }

    public var isAnimal: Bool { self != .olympic }

    /// Diameter in meters of the maximum scoring area.
    public var hitDiameterMeters: Double {
        switch self {
        case .olympic: return 1.22
        case .foamWhitetail: return 0.55
        case .foamElk: return 0.80
        case .foamTurkey: return 0.32   // turkeys have small vitals
        case .foamBoar: return 0.60
        }
    }

    /// World-Y of the scoring bullseye for this target type. The camera always
    /// looks at this height, and the trajectory's "bullseye" world position
    /// uses it too — so aim=0 always means "arrow lands at the visible
    /// scoring centre" regardless of target kind. For animals this is the
    /// heart (lower than the deer/elk shoulder, even lower for boar/turkey).
    public var bullseyeHeightMeters: Double {
        switch self {
        case .olympic:       return 1.30   // standard outdoor boss centre
        case .foamWhitetail: return 0.95   // adult whitetail chest height
        case .foamElk:       return 1.15   // bull elk chest, taller
        case .foamTurkey:    return 0.78   // turkey upper-chest, bird-height
        case .foamBoar:      return 0.62   // boar chest, low to the ground
        }
    }
}

/// Selects which kind of targets appear during a match.
///
/// Kept binary on purpose — earlier versions had a third "standard mix"
/// (Olympic first third + animals after) but it was confusing in the UI
/// because it overlapped with both pure modes. Olympic is the default
/// because most new players recognise the boss target immediately.
public enum TargetMode: String, Codable, Sendable, CaseIterable {
    /// Paper Olympic 10-ring boss for every shot — the classic target.
    case olympic
    /// 3D animal targets only, rotating in a fixed sequence (whitetail →
    /// turkey → boar → repeat) with two arrows per animal so each player
    /// shoots the same animal twice before it changes.
    case animalsOnly

    public var displayName: String {
        switch self {
        case .olympic:     return "Olympic"
        case .animalsOnly: return "3D Animals"
        }
    }
}

/// A configured shooting station: distance + target + wind for one arrow.
public struct ShotStation: Codable, Sendable, Equatable {
    public let distanceMeters: Double
    public let target: TargetKind
    public let wind: Wind
    public let sceneTheme: SceneTheme
    public let timeOfDay: TimeOfDay
    public let weather: Weather

    public init(
        distanceMeters: Double,
        target: TargetKind,
        wind: Wind,
        sceneTheme: SceneTheme,
        timeOfDay: TimeOfDay = .noon,
        weather: Weather = .clear
    ) {
        self.distanceMeters = distanceMeters
        self.target = target
        self.wind = wind
        self.sceneTheme = sceneTheme
        self.timeOfDay = timeOfDay
        self.weather = weather
    }
}

public enum SceneTheme: String, Codable, Sendable, CaseIterable {
    case alpineMeadow
    case desertCanyon
    case forestClearing
    case coastalBluff

    public var displayName: String {
        switch self {
        case .alpineMeadow: return "Alpine Meadow"
        case .desertCanyon: return "Desert Canyon"
        case .forestClearing: return "Forest Clearing"
        case .coastalBluff: return "Coastal Bluff"
        }
    }
}

public enum TimeOfDay: String, Codable, Sendable, CaseIterable {
    case sunrise
    case noon
    case sunset
    case night

    public var displayName: String {
        switch self {
        case .sunrise: return "Sunrise"
        case .noon: return "Noon"
        case .sunset: return "Sunset"
        case .night: return "Night"
        }
    }
}

public enum Weather: String, Codable, Sendable, CaseIterable {
    case clear
    case rain
    case snow

    public var displayName: String {
        switch self {
        case .clear: return "Clear"
        case .rain: return "Rain"
        case .snow: return "Snow"
        }
    }
}
