import Foundation

public enum Scoring {

    /// Olympic 122cm boss: 10 ring at 6.1cm radius, then 12.2cm wide rings out to 61cm.
    /// https://www.worldmarksman.sport/sport/equipment/targets
    public static func olympicScore(hitRadiusMeters r: Double) -> Int {
        let ringWidth = 0.061  // 12.2cm diameter rings → 6.1cm increments
        guard !r.isNaN else { return 0 }   // Int(NaN) would trap
        if r <= ringWidth { return 10 }
        if r > 0.610 { return 0 }
        let ring = Int(r / ringWidth) + 1
        return max(0, 11 - ring)
    }

    /// IBO-style 3D animal scoring. Center ring = 11, ten = 10, eight = 8, five = 5, hide = 0.
    public static func animalScore(hitRadiusMeters r: Double, target: TargetKind) -> Int {
        let killZone = target.hitDiameterMeters / 2
        if r <= killZone * 0.10 { return 11 } // dead-center "X" spot
        if r <= killZone * 0.22 { return 10 } // 10 ring
        if r <= killZone * 0.55 { return 8 }  // 8 ring
        if r <= killZone { return 5 }
        return 0
    }

    /// AR500 steel plate scoring: concentric like Olympic but on a 30cm
    /// plate. Center 10cm = 10, then 5cm rings 9/8/7, off-plate = 0.
    public static func steelScore(hitRadiusMeters r: Double) -> Int {
        if r <= 0.05 { return 10 }
        if r <= 0.10 { return 9 }
        if r <= 0.15 { return 8 }
        return 0
    }

    /// Glass-bottle scoring: shatter only if the bullet clips the body.
    /// Smaller bottles score more points to reward precision. Returns
    /// the shatter score on hit, 0 on miss.
    public static func bottleScore(hitRadiusMeters r: Double, target: TargetKind) -> Int {
        let radius = target.hitDiameterMeters / 2
        guard r <= radius else { return 0 }
        switch target {
        case .bottleSmall:  return 15
        case .bottleMedium: return 10
        case .bottleLarge:  return 5
        default:            return 0
        }
    }

    public static func score(for shot: Shot.Type = Shot.self, hit: HitPoint, target: TargetKind) -> Int {
        let r = hit.radiusMeters
        switch target {
        case .olympic: return olympicScore(hitRadiusMeters: r)
        case .foamWhitetail, .foamElk, .foamTurkey, .foamBoar:
            return animalScore(hitRadiusMeters: r, target: target)
        case .steelPlate:
            return steelScore(hitRadiusMeters: r)
        case .bottleSmall, .bottleMedium, .bottleLarge:
            return bottleScore(hitRadiusMeters: r, target: target)
        }
    }
}
