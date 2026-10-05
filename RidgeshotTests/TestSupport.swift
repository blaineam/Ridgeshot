import Foundation
import XCTest
import RidgeshotCore
@testable import Ridgeshot

/// Fixture builders + a throwaway UserDefaults suite per test.
enum Fixtures {

    static func station(_ target: TargetKind = .olympic, meters: Double = 250) -> ShotStation {
        ShotStation(
            distanceMeters: meters,
            target: target,
            wind: Wind(headingRadians: .pi / 2, speedMetersPerSecond: 2.5),
            sceneTheme: .alpineMeadow,
            timeOfDay: .sunset,
            weather: .rain
        )
    }

    static func shot(score: Int, end: Int = 0, index: Int = 0,
                     target: TargetKind = .olympic, meters: Double = 250) -> Shot {
        Shot(
            endIndex: end,
            shotIndex: index,
            station: station(target, meters: meters),
            chosenHoldoverYards: 300,
            aimOffset: AimOffset(xMeters: 0.0123, yMeters: -0.0456),
            hitPoint: HitPoint(xMeters: 0.0211, yMeters: 0.0377),
            score: score,
            holdSeconds: 2.25
        )
    }

    /// A completed-length match with `shotsPerPlayer` recorded shots per side.
    static func match(format: MatchFormat = .classic,
                      targetMode: TargetMode = .olympic,
                      shotsPerPlayer: Int = 0,
                      p1Score: Int = 5, p2Score: Int = 4,
                      id: UUID = UUID(),
                      originator: String? = nil,
                      player1: Player = Player(id: "G:alpha", displayName: "Alpha"),
                      player2: Player = Player(id: "G:bravo", displayName: "Bravo")) -> Match {
        var m = Match(id: id, format: format, player1: player1, player2: player2,
                      targetMode: targetMode, rangeSeed: 0xFEED_FACE,
                      iMessageOriginatorId: originator)
        let per = format.shotsPerEnd
        m.shotsByPlayer[.one] = (0..<shotsPerPlayer).map {
            shot(score: p1Score, end: $0 / per, index: $0 % per)
        }
        m.shotsByPlayer[.two] = (0..<shotsPerPlayer).map {
            shot(score: p2Score, end: $0 / per, index: $0 % per)
        }
        return m
    }
}

/// A fresh, empty UserDefaults suite removed on deinit/cleanup.
final class ScratchDefaults {
    let name = "ridgeshot.tests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: name)!
    }

    func tearDown() {
        defaults.removePersistentDomain(forName: name)
    }
}
