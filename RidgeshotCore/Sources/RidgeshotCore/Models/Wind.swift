import Foundation

public struct Wind: Codable, Sendable, Equatable {
    /// Compass heading wind is blowing FROM, in radians. 0 = wind from shooter's back (tail wind).
    public let headingRadians: Double
    /// Speed in m/s. Realistic range 0…12.
    public let speedMetersPerSecond: Double

    public init(headingRadians: Double, speedMetersPerSecond: Double) {
        self.headingRadians = headingRadians
        self.speedMetersPerSecond = speedMetersPerSecond
    }

    /// Lateral component (positive = pushing arrow to shooter's right).
    public var lateralComponent: Double {
        speedMetersPerSecond * sin(headingRadians)
    }

    /// Drag component along arrow travel (positive = head wind slowing arrow).
    public var headOnComponent: Double {
        speedMetersPerSecond * cos(headingRadians)
    }

    public var compassLabel: String {
        let normalized = (headingRadians.truncatingRemainder(dividingBy: 2 * .pi) + 2 * .pi)
            .truncatingRemainder(dividingBy: 2 * .pi)
        let degrees = normalized * 180 / .pi
        let labels = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int((degrees + 22.5) / 45) % 8
        return labels[index]
    }
}
