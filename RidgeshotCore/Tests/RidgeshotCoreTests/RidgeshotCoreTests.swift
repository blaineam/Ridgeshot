import XCTest
@testable import RidgeshotCore

final class RidgeshotCoreTests: XCTestCase {

    func testOlympicBullseyeScoresTen() {
        let hit = HitPoint(xMeters: 0, yMeters: 0)
        XCTAssertEqual(Scoring.olympicScore(hitRadiusMeters: hit.radiusMeters), 10)
    }

    func testOlympicEdgeIsOne() {
        XCTAssertEqual(Scoring.olympicScore(hitRadiusMeters: 0.59), 1)
        XCTAssertEqual(Scoring.olympicScore(hitRadiusMeters: 0.62), 0)
    }

    func testAnimalKillZoneSpotIsEleven() {
        let r = TargetKind.foamWhitetail.hitDiameterMeters * 0.04
        XCTAssertEqual(Scoring.animalScore(hitRadiusMeters: r, target: .foamWhitetail), 11)
    }

    func testAnimalOffTargetIsZero() {
        let r = TargetKind.foamElk.hitDiameterMeters + 0.1
        XCTAssertEqual(Scoring.animalScore(hitRadiusMeters: r, target: .foamElk), 0)
    }

    func testPhysicsCorrectPinHitsCenterInCalm() {
        // True distance 30m, choose 30yd pin (~27.4m), no wind → expect near-bullseye
        let calm = Wind(headingRadians: 0, speedMetersPerSecond: 0)
        let hit = ArrowPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenPinYards: 30,
            targetDistanceMeters: 27.43,
            wind: calm
        )
        XCTAssertLessThan(hit.radiusMeters, 0.05) // within 5 cm
    }

    func testPhysicsCrosswindPushesArrow() {
        let crosswind = Wind(headingRadians: .pi / 2, speedMetersPerSecond: 8)
        let hit = ArrowPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenPinYards: 30,
            targetDistanceMeters: 27.43,
            wind: crosswind
        )
        XCTAssertGreaterThan(hit.xMeters, 0.05)
    }

    /// Regression: a strong breeze (5 m/s ≈ 11 mph) at 16m must not blow the
    /// arrow off a 1.22m olympic target. Earlier the bug produced ~1m of drift.
    /// At the game-tuned launch speed (55 m/s) and windDragFactor 0.30,
    /// 5 m/s × 0.30 × (16/55) ≈ 0.44m. That's enough to push the arrow off
    /// the 10-ring but it must still land somewhere on the 0.61m-radius face.
    func testRealisticBreezeDoesNotBlowArrowOffTarget() {
        let breeze = Wind(headingRadians: .pi / 2, speedMetersPerSecond: 5)
        let hit = ArrowPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenPinYards: 20,
            targetDistanceMeters: 16.0,
            wind: breeze
        )
        // Target radius is 0.61m. Drift should still keep the arrow on the face.
        XCTAssertLessThan(abs(hit.xMeters), 0.60, "5 m/s crosswind drifted arrow \(hit.xMeters)m at 16m")
    }

    /// The trajectory's final point MUST equal the computed hit point. If they
    /// disagree, the user sees an arrow land somewhere and get scored elsewhere.
    func testTrajectoryEndsAtComputedHitPoint() {
        let wind = Wind(headingRadians: .pi / 3, speedMetersPerSecond: 4)
        let aim = AimOffset(xMeters: 0.10, yMeters: -0.05)
        let hit = ArrowPhysics.computeHit(
            aimOffset: aim,
            chosenPinYards: 30,
            targetDistanceMeters: 22.0,
            wind: wind
        )
        let traj = ArrowPhysics.trajectory(
            aimOffset: aim,
            chosenPinYards: 30,
            targetDistanceMeters: 22.0,
            wind: wind,
            samples: 16
        )
        let last = traj.last!
        XCTAssertEqual(Double(last.x), hit.xMeters, accuracy: 0.001, "trajectory end x \(last.x) != computed hit \(hit.xMeters)")
        XCTAssertEqual(Double(last.y), hit.yMeters, accuracy: 0.001, "trajectory end y \(last.y) != computed hit \(hit.yMeters)")
    }

    /// A focused shot at default pin distance in calm wind hits ≥9.
    func testFocusedShotInCalmWindHitsHighScore() {
        let calm = Wind(headingRadians: 0, speedMetersPerSecond: 0)
        // 20yd pin → 18.29m. Shoot at 20yd target.
        let hit = ArrowPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenPinYards: 20,
            targetDistanceMeters: 18.29,
            wind: calm
        )
        let score = Scoring.olympicScore(hitRadiusMeters: hit.radiusMeters)
        XCTAssertGreaterThanOrEqual(score, 9, "focused calm shot scored only \(score)")
    }

    func testMatchEngineRecordsAndAdvances() {
        var match = Match(
            format: .quickfire,
            player1: .localGuest,
            player2: .localChallenger,
            rangeSeed: 42
        )
        let station = MatchEngine.currentStation(for: match)!
        let shot = Shot(
            endIndex: 0,
            arrowIndex: 0,
            station: station,
            chosenPinYards: 30,
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            hitPoint: HitPoint(xMeters: 0, yMeters: 0),
            score: 10,
            holdSeconds: 1.5
        )
        match = MatchEngine.recordShot(shot, in: match)
        XCTAssertEqual(match.score(for: .one), 10)
        XCTAssertEqual(match.currentShooter, .two)
        XCTAssertEqual(match.arrowIndex, 0) // p2 still on arrow 0 of end 0
    }

    func testDeterministicRangeGeneratesSameStations() {
        let m1 = Match(format: .classic, player1: .localGuest, player2: .localChallenger, rangeSeed: 12345)
        let m2 = Match(format: .classic, player1: .localGuest, player2: .localChallenger, rangeSeed: 12345)
        let s1 = RangeBuilder.stations(for: m1)
        let s2 = RangeBuilder.stations(for: m2)
        XCTAssertEqual(s1, s2)
    }
}
