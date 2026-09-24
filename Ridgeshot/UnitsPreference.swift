import Foundation
import SwiftUI

/// Imperial vs metric — chosen once in Settings, used everywhere distance is shown.
/// The first-launch default tracks the user's system locale (so a US user
/// gets yards, a German user gets metres) and persists once they pick in
/// Settings. Pin yardages (20/30/40/50) are intrinsically imperial, but
/// metric users get the metres conversion for display.
enum DistanceUnits: String, CaseIterable, Identifiable {
    case imperial   // yards
    case metric     // metres

    var id: String { rawValue }
    var displayName: String { self == .imperial ? String(localized: "Imperial (yd)") : String(localized: "Metric (m)") }
    var unitLabel: String { self == .imperial ? "yd" : "m" }

    /// First-launch default derived from the system locale's
    /// `measurementSystem` (iOS 16+). US and UK locales report `.us` /
    /// `.uk` and read as imperial; everything else reads as metric.
    static var localeDefault: DistanceUnits {
        switch Locale.current.measurementSystem {
        case .us, .uk: return .imperial
        default:       return .metric
        }
    }
}

@MainActor
final class UnitsPreference: ObservableObject {
    static let key = "ridgeshot.distanceUnits"

    @Published var units: DistanceUnits {
        didSet { UserDefaults.standard.set(units.rawValue, forKey: Self.key) }
    }

    init() {
        // Locale-based first-launch default — overridden once the user
        // saves a choice in Settings (the raw string lands in
        // UserDefaults and wins on every subsequent launch).
        if let raw = UserDefaults.standard.string(forKey: Self.key),
           let stored = DistanceUnits(rawValue: raw) {
            self.units = stored
        } else {
            self.units = DistanceUnits.localeDefault
        }
    }

    /// Convert a distance in meters to the chosen unit + format with the right label.
    /// e.g. (18.29, imperial) -> "20 yd", (18.29, metric) -> "18 m"
    func formatDistance(meters: Double) -> String {
        switch units {
        case .imperial:
            let yards = Int((meters / 0.9144).rounded())
            return "\(yards) yd"
        case .metric:
            let m = Int(meters.rounded())
            return "\(m) m"
        }
    }

    /// Convert a wind magnitude in m/s into the chosen unit (signless — formatted
    /// with a fixed decimal). Imperial = mph (1 m/s ≈ 2.237 mph), metric = m/s.
    func formatWindSpeed(metersPerSecond: Double) -> String {
        switch units {
        case .imperial:
            let mph = metersPerSecond * 2.2369362921
            return String(format: "%.1f", mph)
        case .metric:
            return String(format: "%.1f", metersPerSecond)
        }
    }

    /// Short label for wind speed unit — used under the magnitude.
    var windSpeedUnitLabel: String {
        switch units {
        case .imperial: return "mph"
        case .metric:   return "m/s"
        }
    }
}
