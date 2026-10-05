import XCTest
import GameKit
import RidgeshotCore
@testable import Ridgeshot

/// Pure Game Center rules extracted from GameCenterManager: deterministic
/// p1/p2 seeding, participant outcomes, per-mode matchmaking pools and the
/// accuracy board value.
@MainActor
final class GameCenterSeedingTests: XCTestCase {

    private let alice = Player(id: "G:1000", displayName: "Alice")
    private let bob = Player(id: "G:2000", displayName: "Bob")

    func testLexicallySmallerIdIsPlayerOneRegardlessOfWhoIsLocal() throws {
        let fromAlice = try XCTUnwrap(GameCenterManager.seededPlayers(
            localPlayer: alice, opponentId: bob.id, opponentDisplayName: "Bob"))
        let fromBob = try XCTUnwrap(GameCenterManager.seededPlayers(
            localPlayer: bob, opponentId: alice.id, opponentDisplayName: "Alice"))
        XCTAssertEqual(fromAlice.player1.id, "G:1000")
        XCTAssertEqual(fromAlice.player2.id, "G:2000")
        // Both devices converge on the same slot assignment.
        XCTAssertEqual(fromBob.player1.id, fromAlice.player1.id)
        XCTAssertEqual(fromBob.player2.id, fromAlice.player2.id)
    }

    func testOrderingIsLexicalNotNumeric() throws {
        let local = Player(id: "G:9", displayName: "Nine")
        let seeded = try XCTUnwrap(GameCenterManager.seededPlayers(
            localPlayer: local, opponentId: "G:10", opponentDisplayName: "Ten"))
        XCTAssertEqual(seeded.player1.id, "G:10", "\"G:10\" < \"G:9\" lexically")
        XCTAssertEqual(seeded.player2.id, "G:9")
    }

    func testEmptyOrMissingOpponentIdIsRefused() {
        XCTAssertNil(GameCenterManager.seededPlayers(localPlayer: alice, opponentId: "", opponentDisplayName: "x"))
        XCTAssertNil(GameCenterManager.seededPlayers(localPlayer: alice, opponentId: nil, opponentDisplayName: "x"))
    }

    func testBlankOpponentNameFallsBackButIdIsReal() throws {
        let seeded = try XCTUnwrap(GameCenterManager.seededPlayers(
            localPlayer: alice, opponentId: "G:3000", opponentDisplayName: ""))
        let opp = seeded.player2
        XCTAssertEqual(opp.id, "G:3000", "never the literal \"opponent\" placeholder")
        XCTAssertFalse(opp.displayName.isEmpty)
    }

    func testSeededPlayersHaveDistinctTrailColours() throws {
        for _ in 0..<25 {
            let s = try XCTUnwrap(GameCenterManager.seededPlayers(
                localPlayer: alice, opponentId: bob.id, opponentDisplayName: "Bob"))
            XCTAssertNotEqual(s.player1.trailColorRaw, s.player2.trailColorRaw)
            XCTAssertNotNil(BulletTrailColor(rawValue: s.player1.trailColorRaw))
            XCTAssertNotNil(BulletTrailColor(rawValue: s.player2.trailColorRaw))
        }
    }

    // MARK: - Participant outcomes

    private func finished(_ outcome: MatchOutcome) -> Match {
        var m = Match(format: .quickfire, player1: alice, player2: bob)
        m.outcome = outcome
        return m
    }

    func testWinnerAndLoserOutcomes() {
        let p1Won = finished(.player1Won)
        // Alice (slot one) is local.
        XCTAssertEqual(GameCenterManager.participantOutcome(for: p1Won, localSlot: .one, isLocalParticipant: true), .won)
        XCTAssertEqual(GameCenterManager.participantOutcome(for: p1Won, localSlot: .one, isLocalParticipant: false), .lost)
        // Bob (slot two) is local on his device.
        XCTAssertEqual(GameCenterManager.participantOutcome(for: p1Won, localSlot: .two, isLocalParticipant: true), .lost)
        XCTAssertEqual(GameCenterManager.participantOutcome(for: p1Won, localSlot: .two, isLocalParticipant: false), .won)

        let p2Won = finished(.player2Won)
        XCTAssertEqual(GameCenterManager.participantOutcome(for: p2Won, localSlot: .two, isLocalParticipant: true), .won)
        XCTAssertEqual(GameCenterManager.participantOutcome(for: p2Won, localSlot: .two, isLocalParticipant: false), .lost)
    }

    func testTieIsTiedForEveryone() {
        let tie = finished(.tiedAwaitingShootOff)
        for slot in [PlayerSlot.one, .two] {
            for isLocal in [true, false] {
                XCTAssertEqual(GameCenterManager.participantOutcome(for: tie, localSlot: slot, isLocalParticipant: isLocal), .tied)
            }
        }
    }

    // MARK: - Matchmaking pools

    func testEveryTargetModeHasItsOwnNonDefaultPlayerGroup() {
        let groups = TargetMode.allCases.map(\.gameCenterPlayerGroup)
        XCTAssertEqual(Set(groups).count, TargetMode.allCases.count, "pools must be disjoint")
        XCTAssertFalse(groups.contains(0), "group 0 is the legacy pre-gate pool")
        XCTAssertEqual(TargetMode.olympic.gameCenterPlayerGroup, 1)
        XCTAssertEqual(TargetMode.animalsOnly.gameCenterPlayerGroup, 2)
        XCTAssertEqual(TargetMode.steelOnly.gameCenterPlayerGroup, 3)
        XCTAssertEqual(TargetMode.bottleBlast.gameCenterPlayerGroup, 4)
    }

    func testMinorCanNeverRequestTheAnimalPool() {
        for mode in TargetMode.allCases {
            let requested = ContentGate.sanitizedTargetMode(mode, isAdultVerified: false)
            XCTAssertNotEqual(requested.gameCenterPlayerGroup, TargetMode.animalsOnly.gameCenterPlayerGroup)
        }
    }

    // MARK: - Leaderboard ids + accuracy

    func testLeaderboardIdsAreUniqueAndStable() {
        XCTAssertEqual(Set(GameCenterManager.allLeaderboardIDs).count, GameCenterManager.allLeaderboardIDs.count)
        XCTAssertEqual(GameCenterManager.winsLeaderboardID, "ridgeshot.global.wins")
        XCTAssertEqual(GameCenterManager.longestShotLeaderboardID, "ridgeshot.longest.shot")
        XCTAssertEqual(GameCenterManager.tenRingLeaderboardID, "ridgeshot.tenring.count")
        XCTAssertEqual(GameCenterManager.accuracyLeaderboardID, "ridgeshot.accuracy.percent")
        XCTAssertEqual(GameCenterManager.seasonScoreLeaderboardID, "ridgeshot.season.score")
    }

    func testAccuracyBasisPoints() {
        XCTAssertNil(GameCenterManager.accuracyBasisPoints(for: []))
        XCTAssertEqual(GameCenterManager.accuracyBasisPoints(for: [Fixtures.shot(score: 10)]), 10_000)
        XCTAssertEqual(GameCenterManager.accuracyBasisPoints(for: [Fixtures.shot(score: 5), Fixtures.shot(score: 10)]), 7_500)
        XCTAssertEqual(GameCenterManager.accuracyBasisPoints(for: [Fixtures.shot(score: 0)]), 0)
        // X (11) and small-bottle (15) clamp to 10 — can't exceed 100 %.
        XCTAssertEqual(GameCenterManager.accuracyBasisPoints(for: [Fixtures.shot(score: 11), Fixtures.shot(score: 15)]), 10_000)
        XCTAssertEqual(GameCenterManager.accuracyBasisPoints(for: [Fixtures.shot(score: 11), Fixtures.shot(score: 4)]), 7_000)
    }
}
