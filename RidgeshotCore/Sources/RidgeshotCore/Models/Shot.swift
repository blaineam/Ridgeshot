import Foundation

/// A single recorded arrow. Captures both the inputs the player made and the score result.
/// Codable so it can be round-tripped through Game Center / iMessage.
public struct Shot: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let endIndex: Int
    public let arrowIndex: Int
    public let station: ShotStation

    /// Pin the shooter aligned to, in yards (matching the four sight pins).
    public let chosenPinYards: Int

    /// Aim offset on the target plane in meters (x = right, y = up), AFTER sway is applied at release.
    public let aimOffset: AimOffset

    /// 2D hit position on target plane in meters. Origin = bullseye / center kill zone.
    public let hitPoint: HitPoint

    /// Final scoring ring (Olympic) or zone (animal). 0 = miss.
    public let score: Int

    /// Hold time at release, in seconds, from start of draw until loose.
    public let holdSeconds: Double

    public init(
        id: UUID = UUID(),
        endIndex: Int,
        arrowIndex: Int,
        station: ShotStation,
        chosenPinYards: Int,
        aimOffset: AimOffset,
        hitPoint: HitPoint,
        score: Int,
        holdSeconds: Double
    ) {
        self.id = id
        self.endIndex = endIndex
        self.arrowIndex = arrowIndex
        self.station = station
        self.chosenPinYards = chosenPinYards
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
