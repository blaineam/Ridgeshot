import Foundation

/// The one small seam between "what a player owns" and "what the app unlocks".
///
/// Every game in the portfolio gates its optional extras through a type that
/// answers `isActive`. Ridgeshot's own packs are one source (handled inside
/// `PackStore`); the Player Won subscription bundle plugs in as a second
/// source (any active source unlocks every pack), with no change to the
/// gating code or the UI.
protocol PackEntitlementSource: Sendable {
    /// Cheap, offline-safe answer; may be a cached value.
    var isActive: Bool { get }
}

/// A source that is never active.
struct NoBundleEntitlement: PackEntitlementSource {
    var isActive: Bool { false }
}
