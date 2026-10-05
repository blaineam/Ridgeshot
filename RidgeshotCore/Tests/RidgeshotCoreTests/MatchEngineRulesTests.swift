import XCTest
@testable import RidgeshotCore

/// 1v1 rules for `MatchEngine`: strict alternation, shot/end rollover per
/// format, the early-win threshold (only when shot counts are equal), the
/// full-round winner, ties → shoot-off, and turn ownership on `Match`.
final class MatchEngineRulesTests: XCTestCase {

    private let p1 = Player(id: "A-player", displayName: "Alice")
    private let p2 = Player(id: "B-player", displayName: "Bob")

    private func duel(_ format: MatchFormat, seed: UInt64 = 7) -> Match {
        Match(format: format, player1: p1, player2: p2, targetMode: .olympic, rangeSeed: seed)
    }

    private func shot(_ match: Match, score: Int) -> Shot {
        Shot(
            endIndex: match.endIndex,
            shotIndex: match.shotIndex,
            station: ShotStation(
                distanceMeters: 200,
                target: .olympic,
                wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
                sceneTheme: .forestClearing
            ),
            chosenHoldoverYards: 200,
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            hitPoint: HitPoint(xMeters: 0, yMeters: 0),
            score: score,
            holdSeconds: 1
        )
    }

    /// Play a sequence of scores alternating P1, P2, P1, …
    private func play(_ match: Match, _ scores: [Int]) -> Match {
        scores.reduce(match) { m, s in MatchEngine.recordShot(shot(m, score: s), in: m) }
    }

    // MARK: - Alternation & rollover

    func testShootersStrictlyAlternateAndShotsLandOnTheShooter() {
        var m = duel(.classic)
        var expected: PlayerSlot = .one
        for i in 0..<10 {
            XCTAssertEqual(m.currentShooter, expected, "shot \(i)")
            m = MatchEngine.recordShot(shot(m, score: 1), in: m)
            expected = expected.opponent
        }
        XCTAssertEqual(m.shotsTaken(by: .one), 5)
        XCTAssertEqual(m.shotsTaken(by: .two), 5)
    }

    func testShotIndexOnlyAdvancesAfterBothPlayersShoot() {
        var m = duel(.quickfire)
        m = MatchEngine.recordShot(shot(m, score: 1), in: m)
        XCTAssertEqual(m.shotIndex, 0, "P1 alone must not advance the shot index")
        XCTAssertEqual(m.endIndex, 0)
        m = MatchEngine.recordShot(shot(m, score: 1), in: m)
        XCTAssertEqual(m.shotIndex, 1)
        XCTAssertEqual(m.endIndex, 0)
    }

    func testEndRollsOverAfterShotsPerEndForEachFormat() {
        for format in MatchFormat.allCases {
            var m = duel(format)
            // Both players shoot a full end of 1-pointers (never near threshold).
            m = play(m, Array(repeating: 1, count: format.shotsPerEnd * 2))
            XCTAssertEqual(m.endIndex, 1, "\(format) end did not roll over")
            XCTAssertEqual(m.shotIndex, 0, "\(format) shot index did not reset")
            XCTAssertEqual(m.currentShooter, .one, "\(format) end must start with P1")
            XCTAssertEqual(m.outcome, .inProgress)
        }
    }

    func testFormatRuleTable() {
        XCTAssertEqual(MatchFormat.quickfire.endsCount * MatchFormat.quickfire.shotsPerEnd, 9)
        XCTAssertEqual(MatchFormat.classic.endsCount * MatchFormat.classic.shotsPerEnd, 30)
        XCTAssertEqual(MatchFormat.tournament.endsCount * MatchFormat.tournament.shotsPerEnd, 30)
        XCTAssertEqual(MatchFormat.quickfire.winThreshold, 18)
        XCTAssertEqual(MatchFormat.classic.winThreshold, 30)
        XCTAssertEqual(MatchFormat.tournament.winThreshold, 30)
    }

    // MARK: - Early threshold win

    func testQuickfireEarlyWinAtEighteenOnceShotCountsEqual() {
        // P1: 10, 10 = 20 ≥ 18. P2: 1, 1.
        var m = duel(.quickfire)
        m = play(m, [10, 1, 10])
        XCTAssertEqual(m.outcome, .inProgress,
                       "P1 crossed 18 mid-pair — P2 still owed a shot, no win yet")
        m = play(m, [1])
        XCTAssertEqual(m.outcome, .player1Won)
    }

    func testEarlyWinRequiresReachingThreshold() {
        // Quickfire: P1 17 vs P2 0 after equal shots — below 18, play on.
        var m = duel(.quickfire)
        m = play(m, [10, 0, 7, 0])
        XCTAssertEqual(m.score(for: .one), 17)
        XCTAssertEqual(m.outcome, .inProgress)
        m = play(m, [1, 0])
        XCTAssertEqual(m.outcome, .player1Won)
    }

    func testClassicThresholdIsThirtyNotEighteen() {
        var m = duel(.classic)
        m = play(m, [10, 0, 10, 0])     // 20 vs 0
        XCTAssertEqual(m.outcome, .inProgress, "classic must not end at quickfire's 18")
        m = play(m, [10, 0])            // 30 vs 0
        XCTAssertEqual(m.outcome, .player1Won)
    }

    func testPlayerTwoCanWinEarly() {
        var m = duel(.tournament)
        m = play(m, [0, 10, 0, 10, 0, 10])
        XCTAssertEqual(m.outcome, .player2Won)
    }

    func testNoEarlyWinWhenScoresTiedAboveThreshold() {
        var m = duel(.quickfire)
        m = play(m, [10, 10, 10, 10])   // 20–20
        XCTAssertEqual(m.outcome, .inProgress, "a tie above threshold is not a win")
    }

    // MARK: - Full round

    func testFullRoundWinnerDecidedOnLastShot() {
        // Quickfire 9 shots each, all low so no threshold: P1 9, P2 8.
        var scores: [Int] = []
        for i in 0..<9 { scores += [1, i == 0 ? 0 : 1] }
        var m = play(duel(.quickfire), Array(scores.dropLast()))
        XCTAssertEqual(m.outcome, .inProgress, "P2's last shot still owed")
        m = play(m, [scores.last!])
        XCTAssertEqual(m.score(for: .one), 9)
        XCTAssertEqual(m.score(for: .two), 8)
        XCTAssertEqual(m.outcome, .player1Won)
        XCTAssertTrue(m.isComplete)
    }

    func testFullRoundTieAwaitsShootOff() {
        let m = play(duel(.quickfire), Array(repeating: 1, count: 18))
        XCTAssertEqual(m.score(for: .one), 9)
        XCTAssertEqual(m.score(for: .two), 9)
        XCTAssertEqual(m.outcome, .tiedAwaitingShootOff)
        XCTAssertTrue(m.isComplete)
        XCTAssertNil(MatchEngine.currentStation(for: m), "no regular station past the last end")
    }

    // MARK: - Shoot-off

    func testStartShootOffReopensMatchOnAVirtualExtraEnd() {
        let tied = play(duel(.quickfire, seed: 1234), Array(repeating: 1, count: 18))
        let station = ShotStation(distanceMeters: 300, target: .olympic,
                                  wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
                                  sceneTheme: .alpineMeadow)
        let so = MatchEngine.startShootOff(in: tied, station: station)
        XCTAssertEqual(so.outcome, .inProgress)
        XCTAssertEqual(so.endIndex, MatchFormat.quickfire.endsCount)
        XCTAssertEqual(so.shotIndex, 0)
        XCTAssertNotEqual(so.rangeSeed, tied.rangeSeed)
        // Deterministic: both clients reseed identically.
        XCTAssertEqual(so.rangeSeed, MatchEngine.startShootOff(in: tied, station: station).rangeSeed)
        // Shots + scores are preserved.
        XCTAssertEqual(so.shotsByPlayer, tied.shotsByPlayer)
    }

    /// Sudden death should give BOTH shooters a shot before deciding. The
    /// engine's checkOutcome sees `bothDone` with unequal scores right after
    /// the first shoot-off shot and ends the match before P2 responds.
    /// `startShootOff` is not called from any shipped surface today (ties
    /// stop at `.tiedAwaitingShootOff`), so this is dormant — kept as an
    /// expected failure so it is fixed before shoot-offs are wired up.
    func testShootOffGivesSecondShooterAReply() {
        let tied = play(duel(.quickfire), Array(repeating: 1, count: 18))
        let station = ShotStation(distanceMeters: 300, target: .olympic,
                                  wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
                                  sceneTheme: .alpineMeadow)
        var so = MatchEngine.startShootOff(in: tied, station: station)
        so = MatchEngine.recordShot(shot(so, score: 8), in: so)
        XCTExpectFailure("MatchEngine ends a shoot-off after only the first shooter's shot (dormant: shoot-off is not wired up)")
        XCTAssertEqual(so.outcome, .inProgress)
    }

    // MARK: - currentStation

    func testCurrentStationTracksAbsoluteShotIndex() {
        var m = duel(.classic, seed: 555)
        let stations = RangeBuilder.stations(for: m)
        XCTAssertEqual(MatchEngine.currentStation(for: m), stations[0])
        m = play(m, Array(repeating: 1, count: 2 * 6))  // 6 shots each → end 1, shot 1
        XCTAssertEqual(m.endIndex, 1)
        XCTAssertEqual(m.shotIndex, 1)
        XCTAssertEqual(MatchEngine.currentStation(for: m), stations[6])
    }

    // MARK: - Turn ownership

    func testLocalPlayerSlotMatchesIds() {
        let m = duel(.classic)
        XCTAssertEqual(m.localPlayerSlot(matching: "A-player"), .one)
        XCTAssertEqual(m.localPlayerSlot(matching: "B-player"), .two)
        XCTAssertNil(m.localPlayerSlot(matching: "someone-else"))
    }

    func testIsLocalTurnFollowsCurrentShooter() {
        var m = duel(.classic)
        XCTAssertTrue(m.isLocalTurn(localPlayerId: "A-player"))
        XCTAssertFalse(m.isLocalTurn(localPlayerId: "B-player"))
        m = MatchEngine.recordShot(shot(m, score: 5), in: m)
        XCTAssertFalse(m.isLocalTurn(localPlayerId: "A-player"))
        XCTAssertTrue(m.isLocalTurn(localPlayerId: "B-player"))
    }

    func testPassAndPlayIsAlwaysLocalTurn() {
        var m = Match(format: .quickfire, player1: .localGuest, player2: .localChallenger)
        // The device holder has no Game Center id on either slot.
        for _ in 0..<4 {
            XCTAssertTrue(m.isLocalTurn(localPlayerId: "G:12345"))
            m = MatchEngine.recordShot(shot(m, score: 2), in: m)
        }
    }
}
