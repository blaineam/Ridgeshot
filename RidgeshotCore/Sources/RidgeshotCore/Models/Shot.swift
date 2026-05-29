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
