import XCTest
@testable import RidgeshotCore

final class RidgeshotCoreTests: XCTestCase {

    // MARK: - Scoring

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

    // MARK: - Bullet physics

    /// At the scope zero (200 yd ≈ 182.88 m), aim.y = 0 should land
    /// directly on the bullseye in calm wind — the whole continuous-angle
    /// model collapses to identity here.
    func testZeroDistanceCalmIsBullseye() {
        let calm = Wind(headingRadians: 0, speedMetersPerSecond: 0)
        let hit = BulletPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenHoldoverYards: 200,
            targetDistanceMeters: Double(BulletPhysics.scopeZeroYards) * 0.9144,
            wind: calm
        )
        XCTAssertLessThan(hit.radiusMeters, 0.005, "bullet missed bullseye at zero by \(hit.radiusMeters)m")
    }

    /// BDC: matching the hash to the station distance produces a centred
    /// impact regardless of how far the shot is. Verifies the
    /// auto-compensation kicks in correctly at three distances.
    func testMatchingHashAlwaysCentersShot() {
        let calm = Wind(headingRadians: 0, speedMetersPerSecond: 0)
        for yards in [100, 400, 800] {
            let hit = BulletPhysics.computeHit(
                aimOffset: AimOffset(xMeters: 0, yMeters: 0),
                chosenHoldoverYards: yards,
                targetDistanceMeters: Double(yards) * 0.9144,
                wind: calm
            )
            XCTAssertLessThan(hit.radiusMeters, 0.005, "matching \(yards)yd hash missed centre by \(hit.radiusMeters)m")
        }
    }

    /// BDC: picking a TOO-LOW hash leaves residual drop on a longer
    /// shot. Picking 200yd for a 500yd target → bullet impacts well
    /// below line-of-sight.
    func testLowHashDropsBulletOnLongShot() {
        let calm = Wind(headingRadians: 0, speedMetersPerSecond: 0)
        let hit = BulletPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenHoldoverYards: 200,
            targetDistanceMeters: 500 * 0.9144,
            wind: calm
        )
        XCTAssertLessThan(hit.yMeters, -0.7, "wrong-low hash didn't drop bullet (got \(hit.yMeters)m)")
        XCTAssertGreaterThan(hit.yMeters, -1.5, "drop unreasonably large (got \(hit.yMeters)m)")
    }

    /// BDC: picking a TOO-HIGH hash sends the bullet above the brass dot
    /// on a closer shot. Picking 500yd for a 200yd target → bullet
    /// impacts above line-of-sight.
    func testHighHashRisesBulletOnShortShot() {
        let calm = Wind(headingRadians: 0, speedMetersPerSecond: 0)
        let hit = BulletPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenHoldoverYards: 500,
            targetDistanceMeters: 200 * 0.9144,
            wind: calm
        )
        XCTAssertGreaterThan(hit.yMeters, 0.20, "wrong-high hash didn't rise bullet (got \(hit.yMeters)m)")
    }

    /// Crosswind pushes the bullet sideways. At 500 yd in an 8 m/s
    /// crosswind the drift should be visible but not absurd.
    func testCrosswindDriftsBullet() {
        let crosswind = Wind(headingRadians: .pi / 2, speedMetersPerSecond: 8)
        let hit = BulletPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenHoldoverYards: 500,
            targetDistanceMeters: 500 * 0.9144,
            wind: crosswind
        )
        XCTAssertGreaterThan(hit.xMeters, 0.10, "crosswind didn't drift bullet (got \(hit.xMeters)m)")
        XCTAssertLessThan(hit.xMeters, 0.40, "crosswind drift unreasonably large (got \(hit.xMeters)m)")
    }

    /// The trajectory's final point MUST equal the computed hit point.
    /// If they disagree the player sees the bullet land somewhere and get
    /// scored elsewhere.
    func testTrajectoryEndsAtComputedHitPoint() {
        let wind = Wind(headingRadians: .pi / 3, speedMetersPerSecond: 4)
        let aim = AimOffset(xMeters: 0.05, yMeters: -0.02)
        let target = 400 * 0.9144
        let hit = BulletPhysics.computeHit(
            aimOffset: aim,
            chosenHoldoverYards: 400,
            targetDistanceMeters: target,
            wind: wind
        )
        let traj = BulletPhysics.trajectory(
            aimOffset: aim,
            chosenHoldoverYards: 400,
            targetDistanceMeters: target,
            wind: wind,
            samples: 16
        )
        let last = traj.last!
        XCTAssertEqual(Double(last.x), hit.xMeters, accuracy: 0.001)
        XCTAssertEqual(Double(last.y), hit.yMeters, accuracy: 0.001)
    }

    /// A focused shot at the zero range in calm wind hits ≥9.
    func testFocusedZeroShotInCalmHitsHighScore() {
        let calm = Wind(headingRadians: 0, speedMetersPerSecond: 0)
        let hit = BulletPhysics.computeHit(
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            chosenHoldoverYards: 200,
            targetDistanceMeters: 200 * 0.9144,
            wind: calm
        )
        let score = Scoring.olympicScore(hitRadiusMeters: hit.radiusMeters)
        XCTAssertGreaterThanOrEqual(score, 9, "focused calm shot at zero scored only \(score)")
    }

    // MARK: - Match flow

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
            shotIndex: 0,
            station: station,
            chosenHoldoverYards: 200,
            aimOffset: AimOffset(xMeters: 0, yMeters: 0),
            hitPoint: HitPoint(xMeters: 0, yMeters: 0),
            score: 10,
            holdSeconds: 1.5
        )
        match = MatchEngine.recordShot(shot, in: match)
        XCTAssertEqual(match.score(for: .one), 10)
        XCTAssertEqual(match.currentShooter, .two)
        XCTAssertEqual(match.shotIndex, 0) // p2 still on shot 0 of end 0
    }

    func testDeterministicRangeGeneratesSameStations() {
        let m1 = Match(format: .classic, player1: .localGuest, player2: .localChallenger, rangeSeed: 12345)
        let m2 = Match(format: .classic, player1: .localGuest, player2: .localChallenger, rangeSeed: 12345)
        let s1 = RangeBuilder.stations(for: m1)
        let s2 = RangeBuilder.stations(for: m2)
        XCTAssertEqual(s1, s2)
    }
}
