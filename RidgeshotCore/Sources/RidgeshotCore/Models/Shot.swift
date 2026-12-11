import Foundation

/// A single recorded shot. Captures both the inputs the player made and the score result.
/// Codable so it can be round-tripped through Game Center / iMessage.
public struct Shot: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let endIndex: Int
    public let shotIndex: Int
    public let station: ShotStation

    /// Holdover hash the shooter aligned to on the Christmas-tree reticle, in yards.
    public let chosenHoldoverYards: Int

    /// Aim offset on the target plane in meters (x = right, y = up), AFTER sway is applied at release.
    public let aimOffset: AimOffset

    /// 2D hit position on target plane in meters. Origin = bullseye / center kill zone.
    public let hitPoint: HitPoint

    /// Final scoring ring (Olympic) or zone (animal). 0 = miss.
    public let score: Int

    /// Hold time at release, in seconds, from trigger prep start until break.
    public let holdSeconds: Double

    public init(
        id: UUID = UUID(),
        endIndex: Int,
        shotIndex: Int,
        station: ShotStation,
        chosenHoldoverYards: Int,
        aimOffset: AimOffset,
        hitPoint: HitPoint,
        score: Int,
        holdSeconds: Double
    ) {
        self.id = id
        self.endIndex = endIndex
        self.shotIndex = shotIndex
        self.station = station
        self.chosenHoldoverYards = chosenHoldoverYards
        self.aimOffset = aimOffset
        self.hitPoint = hitPoint
        self.score = score
        self.holdSeconds = holdSeconds
    }
}

public struct AimOffset: Codable, Sendable, Equatable {
    public let xMeters: Double
    public let yMeters: Double
    public init(xMeters: Double, yMeters: Double) {
        self.xMeters = xMeters
        self.yMeters = yMeters
    }
}

public struct HitPoint: Codable, Sendable, Equatable {
    public let xMeters: Double
    public let yMeters: Double
    public init(xMeters: Double, yMeters: Double) {
        self.xMeters = xMeters
        self.yMeters = yMeters
    }
    public var radiusMeters: Double { (xMeters * xMeters + yMeters * yMeters).squareRoot() }
}

extension Shot {
    /// Range check for a shot decoded from an untrusted payload: bounded score
    /// and finite, sane geometry. Keeps a forged payload from inflating a
    /// leaderboard value or feeding NaN/huge doubles into later Int conversions.
    var isWithinBounds: Bool {
        guard (0...15).contains(score),
              (-100_000...100_000).contains(chosenHoldoverYards),
              (0...100_000).contains(endIndex), (0...100_000).contains(shotIndex),
              station.distanceMeters.isFinite, (0...5_000).contains(station.distanceMeters),
              holdSeconds.isFinite, (0...10_000).contains(holdSeconds) else { return false }
        // Wind feeds BulletPhysics.trajectory / the replay scene (Float casts, SceneKit
        // actions), so a forged 1e308 speed or heading must not get that far.
        guard station.wind.headingRadians.isFinite, abs(station.wind.headingRadians) <= 1_000,
              station.wind.speedMetersPerSecond.isFinite, abs(station.wind.speedMetersPerSecond) <= 100
        else { return false }
        for v in [aimOffset.xMeters, aimOffset.yMeters, hitPoint.xMeters, hitPoint.yMeters] {
            guard v.isFinite, abs(v) <= 100_000 else { return false }
        }
        return true
    }
}
