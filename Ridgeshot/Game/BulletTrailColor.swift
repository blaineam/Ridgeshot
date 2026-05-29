import SwiftUI
import UIKit

/// Bullet-trail colors the player can pick in Settings. The raw values
/// double as the UserDefaults storage key — short stable strings so a
/// future rename doesn't break someone's saved preference.
///
/// Lives in `Ridgeshot/Game/` (not `Ridgeshot/UI/`) so the iMessage
/// extension target — which compiles `MarksmanScene` to render the
/// in-bubble game — can also read the player's preference. The host
/// app's `SettingsView` is what *writes* it; both ends share the same
/// UserDefaults key (`bulletTrailColor`).
enum BulletTrailColor: String, CaseIterable, Identifiable {
    case amber, green, red, white, blue

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .amber: return "Amber"
        case .green: return "Green"
        case .red:   return "Red"
        case .white: return "White"
        case .blue:  return "Blue"
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .amber: return Color(red: 1.0, green: 0.65, blue: 0.20)
        case .green: return Color(red: 0.30, green: 1.0, blue: 0.30)
        case .red:   return Color(red: 1.0, green: 0.25, blue: 0.20)
        case .white: return Color.white
        case .blue:  return Color(red: 0.30, green: 0.55, blue: 1.0)
        }
    }

    var uiColor: UIColor {
        switch self {
        case .amber: return UIColor(red: 1.0, green: 0.65, blue: 0.20, alpha: 0.85)
        case .green: return UIColor(red: 0.30, green: 1.0, blue: 0.30, alpha: 0.85)
        case .red:   return UIColor(red: 1.0, green: 0.25, blue: 0.20, alpha: 0.85)
        case .white: return UIColor.white.withAlphaComponent(0.85)
        case .blue:  return UIColor(red: 0.30, green: 0.55, blue: 1.0, alpha: 0.85)
        }
    }

    /// Current player preference. Reads the App Group-shared
    /// UserDefaults each call so a mid-match Settings change in the
    /// host app applies to the next match (and to the iMessage
    /// extension's in-bubble game) without a publisher wired all the
    /// way through SceneKit.
    static func current() -> BulletTrailColor {
        let raw = SharedDefaults.resolved.string(forKey: "bulletTrailColor") ?? "amber"
        return BulletTrailColor(rawValue: raw) ?? .amber
    }
}
