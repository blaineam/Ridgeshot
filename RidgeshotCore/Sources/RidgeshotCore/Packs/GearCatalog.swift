import Foundation

/// Cosmetic gear. Nothing here touches the bullet, the reticle or the score.
public enum GearCatalog {

    // MARK: Tracers (bullet-trail colours)

    /// Trail colours that were already in the app before packs: free forever.
    public static let freeTracers: [String] = ["amber", "green", "red", "white", "blue"]
    /// Trail colours in the Tracers pack.
    public static let paidTracers: [String] = ["orange", "teal", "pink", "gold", "cyan"]

    public static func isPaid(tracer raw: String) -> Bool { paidTracers.contains(raw) }

    /// The trail colour to actually use for a saved choice. A saved paid colour
    /// falls back to amber (the default) while the pack is locked (refund,
    /// lapsed subscription) WITHOUT overwriting the saved choice.
    public static func effectiveTracer(saved raw: String, unlocked: Set<PackID>) -> String {
        isPaid(tracer: raw) && !unlocked.contains(.tracers) ? "amber" : raw
    }

    // MARK: Rifle stock finishes

    /// `standard` is today's behaviour (the slot colour). The others are paid
    /// stock/forend finishes.
    public enum StockFinish: String, CaseIterable, Sendable {
        case standard
        case walnut, carbon, gold, teal, copper

        public var isPaid: Bool { self != .standard }

        public var hex: String? {
            switch self {
            case .standard: return nil
            case .walnut: return "6B4423"
            case .carbon: return "2A2D33"
            case .gold: return "C9A227"
            case .teal: return "1F7A7A"
            case .copper: return "B8643C"
            }
        }
    }

    public static func effectiveFinish(saved raw: String, unlocked: Set<PackID>) -> StockFinish {
        let finish = StockFinish(rawValue: raw) ?? .standard
        return finish.isPaid && !unlocked.contains(.stocks) ? .standard : finish
    }

    /// Stock colour for a player: the chosen finish when owned, else the
    /// slot default (today's behaviour).
    public static func rifleHex(finishRaw: String, unlocked: Set<PackID>, defaultHex: String) -> String {
        effectiveFinish(saved: finishRaw, unlocked: unlocked).hex ?? defaultHex
    }
}
