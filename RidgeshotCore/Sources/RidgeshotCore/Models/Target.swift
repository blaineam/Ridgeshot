import Foundation

public enum TargetKind: String, Codable, Sendable, CaseIterable {
    case olympic         // Standard 122 cm 10-ring boss
    case foamWhitetail   // 3D animal, whitetail deer
    case foamElk         // 3D animal, bull elk
    case foamTurkey      // 3D animal, wild turkey (bipedal, fanned tail)
    case foamBoar        // 3D animal, wild boar (low, tusked)
    case steelPlate      // AR500-style hanging steel plate
    case bottleSmall     // small (beer) glass bottle
    case bottleMedium    // medium glass bottle
    case bottleLarge     // large (wine) glass bottle

    public var displayName: String {
        switch self {
        case .olympic: return String(localized: "Olympic 10-ring", bundle: .module)
        case .foamWhitetail: return String(localized: "Whitetail Deer", bundle: .module)
        case .foamElk: return String(localized: "Bull Elk", bundle: .module)
        case .foamTurkey: return String(localized: "Wild Turkey", bundle: .module)
        case .foamBoar: return String(localized: "Wild Boar", bundle: .module)
        case .steelPlate: return String(localized: "Steel Plate", bundle: .module)
        case .bottleSmall: return String(localized: "Small Bottle", bundle: .module)
        case .bottleMedium: return String(localized: "Bottle", bundle: .module)
        case .bottleLarge: return String(localized: "Large Bottle", bundle: .module)
        }
    }

    public var isAnimal: Bool {
        switch self {
        case .foamWhitetail, .foamElk, .foamTurkey, .foamBoar: return true
        default: return false
        }
    }

    public var isBottle: Bool {
        switch self {
        case .bottleSmall, .bottleMedium, .bottleLarge: return true
        default: return false
        }
    }

    /// Diameter in meters of the maximum scoring area.
    public var hitDiameterMeters: Double {
        switch self {
        case .olympic: return 1.22
        case .foamWhitetail: return 0.55
        case .foamElk: return 0.80
        case .foamTurkey: return 0.32
        case .foamBoar: return 0.60
        case .steelPlate: return 0.30   // ~12" AR500 plate
        case .bottleSmall: return 0.07   // beer bottle
        case .bottleMedium: return 0.10  // soda bottle
        case .bottleLarge: return 0.14   // wine bottle
        }
    }

    /// World-Y of the scoring bullseye for this target type. The camera always
    /// looks at this height, and the trajectory's "bullseye" world position
    /// uses it too — so aim=0 always means "bullet lands at the visible
    /// scoring centre" regardless of target kind.
    public var bullseyeHeightMeters: Double {
        switch self {
        case .olympic:       return 1.30
        case .foamWhitetail: return 0.95
        case .foamElk:       return 1.15
        case .foamTurkey:    return 0.78
        case .foamBoar:      return 0.62
        case .steelPlate:    return 1.40   // hanging from a high frame
        case .bottleSmall:   return 1.05   // sitting on a fence rail
        case .bottleMedium:  return 1.05
        case .bottleLarge:   return 1.05
        }
    }
}

/// Selects which kind of targets appear during a match.
public enum TargetMode: String, Codable, Sendable, CaseIterable {
    /// Paper Olympic 10-ring boss for every shot — the classic target.
    case olympic
    /// 3D animal targets only, rotating in a fixed sequence so each player
    /// shoots the same animal twice before it changes.
    case animalsOnly
    /// AR500 steel plates — the satisfying "ping" round. Every shot is a
    /// hanging plate at a varying distance.
    case steelOnly
    /// Bottle blasting — a fence rail of mixed-size glass bottles. Smaller
    /// bottle = more points. Hit it and watch it shatter.
    case bottleBlast

    public var displayName: String {
        switch self {
        case .olympic:     return String(localized: "Olympic", bundle: .module)
        case .animalsOnly: return String(localized: "3D Animals", bundle: .module)
        case .steelOnly:   return String(localized: "Steel Plates", bundle: .module)
        case .bottleBlast: return String(localized: "Bottle Blast", bundle: .module)
        }
    }
}

/// A configured shooting station: distance + target + wind for one shot.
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
        case .alpineMeadow: return String(localized: "Alpine Meadow", bundle: .module)
        case .desertCanyon: return String(localized: "Desert Canyon", bundle: .module)
        case .forestClearing: return String(localized: "Forest Clearing", bundle: .module)
        case .coastalBluff: return String(localized: "Coastal Bluff", bundle: .module)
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
        case .sunrise: return String(localized: "Sunrise", bundle: .module)
        case .noon: return String(localized: "Noon", bundle: .module)
        case .sunset: return String(localized: "Sunset", bundle: .module)
        case .night: return String(localized: "Night", bundle: .module)
        }
    }
}

public enum Weather: String, Codable, Sendable, CaseIterable {
    case clear
    case rain
    case snow

    public var displayName: String {
        switch self {
        case .clear: return String(localized: "Clear", bundle: .module)
        case .rain: return String(localized: "Rain", bundle: .module)
        case .snow: return String(localized: "Snow", bundle: .module)
        }
    }
}
