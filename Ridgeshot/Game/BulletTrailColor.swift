import SwiftUI
import UIKit
import RidgeshotCore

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
    // Tracers pack (optional one-time purchase). See RidgeshotCore/GearCatalog.
    case orange, teal, pink, gold, cyan

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .amber: return String(localized: "Amber")
        case .green: return String(localized: "Green")
        case .red:   return String(localized: "Red")
        case .white: return String(localized: "White")
        case .blue:  return String(localized: "Blue")
        case .orange: return String(localized: "Orange")
        case .teal:   return String(localized: "Teal")
        case .pink:   return String(localized: "Pink")
        case .gold:   return String(localized: "Gold")
        case .cyan:   return String(localized: "Cyan")
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .amber: return Color(red: 1.0, green: 0.65, blue: 0.20)
        case .green: return Color(red: 0.30, green: 1.0, blue: 0.30)
        case .red:   return Color(red: 1.0, green: 0.25, blue: 0.20)
        case .white: return Color.white
        case .blue:  return Color(red: 0.30, green: 0.55, blue: 1.0)
        case .orange: return Color(red: 1.0, green: 0.45, blue: 0.10)
        case .teal:   return Color(red: 0.10, green: 0.75, blue: 0.68)
        case .pink:   return Color(red: 1.0, green: 0.45, blue: 0.75)
        case .gold:   return Color(red: 0.95, green: 0.80, blue: 0.25)
        case .cyan:   return Color(red: 0.28, green: 0.86, blue: 1.0)
        }
    }

    var uiColor: UIColor {
        switch self {
        case .amber: return UIColor(red: 1.0, green: 0.65, blue: 0.20, alpha: 0.85)
        case .green: return UIColor(red: 0.30, green: 1.0, blue: 0.30, alpha: 0.85)
        case .red:   return UIColor(red: 1.0, green: 0.25, blue: 0.20, alpha: 0.85)
        case .white: return UIColor.white.withAlphaComponent(0.85)
        case .blue:  return UIColor(red: 0.30, green: 0.55, blue: 1.0, alpha: 0.85)
        case .orange: return UIColor(red: 1.0, green: 0.45, blue: 0.10, alpha: 0.85)
        case .teal:   return UIColor(red: 0.10, green: 0.75, blue: 0.68, alpha: 0.85)
        case .pink:   return UIColor(red: 1.0, green: 0.45, blue: 0.75, alpha: 0.85)
        case .gold:   return UIColor(red: 0.95, green: 0.80, blue: 0.25, alpha: 0.85)
        case .cyan:   return UIColor(red: 0.28, green: 0.86, blue: 1.0, alpha: 0.85)
        }
    }

    /// Current player preference. Reads the App Group-shared
    /// UserDefaults each call so a mid-match Settings change in the
    /// host app applies to the next match (and to the iMessage
    /// extension's in-bubble game) without a publisher wired all the
    /// way through SceneKit.
    static func current() -> BulletTrailColor {
        let raw = SharedDefaults.resolved.string(forKey: "bulletTrailColor") ?? "amber"
        // A saved paid colour falls back to amber while the pack is locked
        // (refund, lapsed subscription); the saved choice itself is kept.
        let effective = GearCatalog.effectiveTracer(saved: raw, unlocked: unlockedPacks)
        return BulletTrailColor(rawValue: effective) ?? .amber
    }

    /// True for the colours that need the Tracers pack.
    var isPaid: Bool { GearCatalog.isPaid(tracer: rawValue) }

    /// The colours that were in the app before packs: free for everyone.
    static var freeCases: [BulletTrailColor] { allCases.filter { !$0.isPaid } }

    /// Cached unlock set written by `PackStore` (App Group defaults, so the
    /// iMessage extension reads it too); readable without StoreKit.
    static var unlockedPacks: Set<PackID> { PackUnlockCache(defaults: SharedDefaults.resolved).unlocked }

    /// Pick a color that contrasts with `other`. Used when assigning the
    /// challenger's trail at match-creation time — if both players
    /// would otherwise share the same colour (the seeder doesn't know
    /// the joiner's actual SharedDefaults preference, so we have to
    /// assume they could collide), the challenger gets shifted to a
    /// *randomly-picked* different colour so the two players' tracers
    /// + bullet holes always read as visually distinct on the target.
    ///
    /// **Random rather than deterministic** so rematches between the
    /// same pair don't always land the joiner on the same alternate
    /// colour — which would feel like the picker was ignored — and so
    /// two pass-and-play matches in a row from the same device don't
    /// both stamp player 2 the same way. The randomisation is
    /// performed at seed time only, then persisted into the Match
    /// payload, so both devices observe the same value in the bubble.
    static func differentFrom(_ other: BulletTrailColor) -> BulletTrailColor {
        // Free colours only: an opponent must never receive paid gear.
        let alternatives = BulletTrailColor.freeCases.filter { $0 != other }
        return alternatives.randomElement() ?? .green
    }

    /// Resolve a Player's stored raw trail color to the enum, with a
    /// safe fallback. Centralises the rawValue → enum hop so callers
    /// don't repeat the optional cascade.
    static func forPlayer(_ player: Player) -> BulletTrailColor {
        BulletTrailColor(rawValue: player.trailColorRaw) ?? .amber
    }

    /// Stamp distinct trail colors on a P1/P2 pair at match-creation
    /// time. P1 takes the local device's setting; P2 is forced to a
    /// contrasting color via `differentFrom`. Called from every match-
    /// creation path — pass-and-play, online (Game Center), iMessage
    /// — so the two players' tracers and bullet holes always read as
    /// visually distinct on the target, even when both end up running
    /// off the same device with the same SharedDefaults preference.
    static func stampDistinctColors(p1: inout Player, p2: inout Player) {
        let p1Color = BulletTrailColor.current()
        p1.trailColorRaw = p1Color.rawValue
        RifleFinish.stamp(&p1)
        p2.trailColorRaw = BulletTrailColor.differentFrom(p1Color).rawValue
    }
}
