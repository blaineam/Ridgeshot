import XCTest
@testable import RidgeshotCore

/// Solo-mode lifecycle + personal-best tests. A solo round reuses the
/// Match/MatchEngine machinery with `Player.soloGhost` in slot two: the
/// turn never alternates, every shot advances arrow/end, no early win
/// threshold applies, and the round completes after the full shot count.
final class SoloModeTests: XCTestCase {

    private func soloMatch(format: MatchFormat = .quickfire,
                           targetMode: TargetMode = .olympic) -> Match {
        Match(
            format: format,
            player1: .localGuest,
            player2: .soloGhost,
            targetMode: targetMode,
            rangeSeed: 99
        )
    }

    private func shot(for match: Match, score: Int) -> Shot {
        let station = MatchEngine.currentStation(for: match) ?? ShotStation(
            distanceMeters: 30,
            target: .olympic,
            wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
            sceneTheme: .forestClearing
        )
        return Shot(
            endIndex: match.endIndex,
            shotIndex: match.shotIndex,
            station: station,
            chosenHoldoverYards: 30,
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            hitPoint: HitPoint(xMeters: 0, yMeters: 0),
            score: score,
            holdSeconds: 1.5
        )
    }

    // MARK: - Session lifecycle

    func testSoloMatchIsSoloAndRegularMatchesAreNot() {
        XCTAssertTrue(soloMatch().isSolo)
        let pvp = Match(format: .classic, player1: .localGuest, player2: .localChallenger)
        XCTAssertFalse(pvp.isSolo)
    }

    func testSoloTurnNeverAlternates() {
        var match = soloMatch()
        for _ in 0..<5 {
            match = MatchEngine.recordShot(shot(for: match, score: 5), in: match)
            XCTAssertEqual(match.currentShooter, .one)
        }
        XCTAssertEqual(match.shotsTaken(by: .one), 5)
        XCTAssertEqual(match.shotsTaken(by: .two), 0)
    }

    func testSoloAdvancesShotAndEndEveryShot() {
        var match = soloMatch(format: .quickfire)  // 3 ends × 3 shots
        match = MatchEngine.recordShot(shot(for: match, score: 5), in: match)
        XCTAssertEqual(match.endIndex, 0)
        XCTAssertEqual(match.shotIndex, 1)
        match = MatchEngine.recordShot(shot(for: match, score: 5), in: match)
        match = MatchEngine.recordShot(shot(for: match, score: 5), in: match)
        // Third shot rolls into end 2.
        XCTAssertEqual(match.endIndex, 1)
        XCTAssertEqual(match.shotIndex, 0)
    }

    func testSoloHasNoEarlyThresholdFinish() {
        // Quickfire's 1v1 win threshold is 18 — a solo round must keep
        // going past it and play out all 9 shots.
        var match = soloMatch(format: .quickfire)
        for _ in 0..<3 {
            match = MatchEngine.recordShot(shot(for: match, score: 10), in: match)
        }
        XCTAssertEqual(match.score(for: .one), 30)
        XCTAssertFalse(match.isComplete, "solo plays the full round, no threshold early-out")
    }

    func testSoloCompletesAfterFullShotCount() {
        var match = soloMatch(format: .quickfire)
        let total = match.totalShotsPerPlayer
        for i in 0..<total {
            XCTAssertFalse(match.isComplete, "completed early at shot \(i)")
            match = MatchEngine.recordShot(shot(for: match, score: 7), in: match)
        }
        XCTAssertTrue(match.isComplete)
        XCTAssertEqual(match.outcome, .player1Won)
        XCTAssertEqual(match.score(for: .one), 7 * total)
    }

    func testSoloStationsExistForEveryShotAndRespectTargetMode() {
        var match = soloMatch(format: .classic, targetMode: .olympic)
        let total = match.totalShotsPerPlayer
        for _ in 0..<total {
            guard let station = MatchEngine.currentStation(for: match) else {
                return XCTFail("missing station at end \(match.endIndex) shot \(match.shotIndex)")
            }
            XCTAssertFalse(station.target.isAnimal)
            match = MatchEngine.recordShot(shot(for: match, score: 3), in: match)
        }
        XCTAssertTrue(match.isComplete)
    }

    func testSoloMatchRespectsContentGateLikeAnyMatch() {
        let animals = soloMatch(targetMode: .animalsOnly)
        XCTAssertEqual(
            ContentGate.sanitizedTargetMode(animals.targetMode, isAdultVerified: false),
            .olympic
        )
        XCTAssertEqual(
            ContentGate.sanitizedTargetMode(animals.targetMode, isAdultVerified: true),
            .animalsOnly
        )
    }

    // MARK: - Personal bests

    private func freshBests() -> (SoloPersonalBests, UserDefaults, String) {
        let suite = "solo-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (SoloPersonalBests(defaults: defaults), defaults, suite)
    }

    func testFirstRecordedScoreIsAPersonalBest() {
        let (bests, defaults, suite) = freshBests()
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(bests.best(format: .classic, targetMode: .olympic))
        XCTAssertTrue(bests.record(score: 0, format: .classic, targetMode: .olympic),
                      "the very first round is always a new best, even at 0")
        XCTAssertEqual(bests.best(format: .classic, targetMode: .olympic), 0)
    }

    func testHigherScoreReplacesBestAndLowerDoesNot() {
        let (bests, defaults, suite) = freshBests()
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(bests.record(score: 24, format: .quickfire, targetMode: .olympic))
        XCTAssertFalse(bests.record(score: 24, format: .quickfire, targetMode: .olympic),
                       "equalling the best is not a NEW best")
        XCTAssertFalse(bests.record(score: 11, format: .quickfire, targetMode: .olympic))
        XCTAssertEqual(bests.best(format: .quickfire, targetMode: .olympic), 24)
        XCTAssertTrue(bests.record(score: 25, format: .quickfire, targetMode: .olympic))
        XCTAssertEqual(bests.best(format: .quickfire, targetMode: .olympic), 25)
    }

    func testBestsAreKeyedPerFormatAndTargetMode() {
        let (bests, defaults, suite) = freshBests()
        defer { defaults.removePersistentDomain(forName: suite) }
        bests.record(score: 30, format: .classic, targetMode: .olympic)
        bests.record(score: 12, format: .quickfire, targetMode: .olympic)
        bests.record(score: 18, format: .classic, targetMode: .animalsOnly)
        XCTAssertEqual(bests.best(format: .classic, targetMode: .olympic), 30)
        XCTAssertEqual(bests.best(format: .quickfire, targetMode: .olympic), 12)
        XCTAssertEqual(bests.best(format: .classic, targetMode: .animalsOnly), 18)
        XCTAssertNil(bests.best(format: .tournament, targetMode: .olympic))
    }
}
