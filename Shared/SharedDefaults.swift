import Foundation

/// Single source of truth for the App Group-shared `UserDefaults` suite.
///
/// Lives in `Shared/` so both the main app and the `RidgeshotMessages`
/// extension can read/write the same keys. A tweak the player makes in the
/// host app's Settings sheet — bullet trail colour, reticle illumination,
/// brightness — shows up in the iMessage in-bubble game without any
/// extra plumbing.
///
/// The id matches `IMessageMatchBridge.appGroupID` and the App Group
/// declared in both entitlements.
enum SharedDefaults {

    /// Group identifier — must match the App Group capability registered
    /// on developer.apple.com and listed in both `.entitlements` files.
    static let appGroupID = "group.com.blainemiller.ridgeshot"

    /// Shared suite. Optional because `UserDefaults(suiteName:)` returns
    /// nil if the App Group isn't actually entitled at runtime (e.g.
    /// signing went out with a profile that doesn't include it). Call
    /// sites that wire this into `@AppStorage(_:store:)` pass it as-is —
    /// SwiftUI quietly falls back to `.standard` when nil, so unsigned
    /// previews still work.
    static let store: UserDefaults? = UserDefaults(suiteName: appGroupID)

    /// Resolved store — the shared suite if available, falling back to
    /// `.standard`. Use for direct reads/writes (`SharedDefaults.resolved.set(...)`)
    /// where a non-optional store is more ergonomic.
    static var resolved: UserDefaults { store ?? .standard }
}
