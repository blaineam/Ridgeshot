import Foundation
import RidgeshotCore

/// The local player's rifle stock finish (Stock Finishes pack). Stored in the
/// App Group defaults under `rifleFinish`; `standard` is today's behaviour
/// (the slot colour). A saved paid finish falls back to standard while the
/// pack is locked, without overwriting the choice.
enum RifleFinish {
    static let key = "rifleFinish"

    static var savedRaw: String { SharedDefaults.resolved.string(forKey: key) ?? GearCatalog.StockFinish.standard.rawValue }

    static func current() -> GearCatalog.StockFinish {
        GearCatalog.effectiveFinish(saved: savedRaw, unlocked: BulletTrailColor.unlockedPacks)
    }

    /// Stock/forend colour for the local player at match creation.
    static func stamp(_ player: inout Player) {
        player.rifleColorHex = GearCatalog.rifleHex(finishRaw: savedRaw, unlocked: BulletTrailColor.unlockedPacks,
                                                   defaultHex: player.rifleColorHex)
    }
}
