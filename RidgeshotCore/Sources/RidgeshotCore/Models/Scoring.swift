import Foundation

public enum Scoring {

    /// Olympic 122cm boss: 10 ring at 6.1cm radius, then 12.2cm wide rings out to 61cm.
    /// https://www.worldarchery.sport/sport/equipment/targets
    public static func olympicScore(hitRadiusMeters r: Double) -> Int {
        let ringWidth = 0.061  // 12.2cm diameter rings → 6.1cm increments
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

    public static func score(for shot: Shot.Type = Shot.self, hit: HitPoint, target: TargetKind) -> Int {
        let r = hit.radiusMeters
        switch target {
        case .olympic: return olympicScore(hitRadiusMeters: r)
        case .foamWhitetail, .foamElk, .foamTurkey, .foamBoar:
            return animalScore(hitRadiusMeters: r, target: target)
        }
    }
}
