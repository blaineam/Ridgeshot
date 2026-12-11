import Foundation

/// Ridgeshot's optional one-time packs. Every pack is a separate non-consumable
/// in-app purchase (`com.blainemiller.ridgeshot.pack.<slug>`) and is purely
/// optional: the free app keeps every mode, scene, scoring rule and
/// leaderboard it has today.
///
/// Two kinds:
///   * **Gear** packs are cosmetic only (tracer colours, rifle stock finishes). They
///     change nothing about the bullet, the reticle or the score.
///   * **Range** packs are curated shooting ranges (fixed distances, targets,
///     wind and scene). They add variety, never an edge: matches on a range
///     pack never feed the Game Center leaderboards (see
///     `Match.countsForGlobalBoards`); each range keeps its own local best.
///
/// New packs are added over time by appending a case here and a definition in
/// `RangeCatalog` / `GearCatalog`; nothing else in the engine changes.
public enum PackID: String, CaseIterable, Codable, Sendable {
    // Gear
    case stocks
    case tracers
    // Ranges
    case ladder
    case crosswind
    case steelrun
    case nightfall

    public enum Kind: String, Sendable { case gear, range }

    public var kind: Kind {
        switch self {
        case .stocks, .tracers: return .gear
        case .ladder, .crosswind, .steelrun, .nightfall: return .range
        }
    }

    public static let bundleID = "com.blainemiller.ridgeshot"

    /// App Store product id of the one-time purchase.
    public var productID: String { "\(Self.bundleID).pack.\(rawValue)" }

    public init?(productID: String) {
        let prefix = "\(Self.bundleID).pack."
        guard productID.hasPrefix(prefix), let id = PackID(rawValue: String(productID.dropFirst(prefix.count))) else { return nil }
        self = id
    }

    public static var gearPacks: [PackID] { allCases.filter { $0.kind == .gear } }
    public static var rangePacks: [PackID] { allCases.filter { $0.kind == .range } }

    /// True when this pack's range puts 3D animal targets on the line (none
    /// ship today; a future one follows the same adult-verification gate as
    /// the 3D Animals mode).
    public var containsAnimalTargets: Bool {
        RangeCatalog.definition(for: self)?.containsAnimalTargets ?? false
    }
}
