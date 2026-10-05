import XCTest
@testable import RidgeshotCore

/// Steel / bottle scoring, the per-kind `Scoring.score` dispatch, holdover
/// selection and wind components.
final class ScoringAndWindTests: XCTestCase {

    // MARK: - Steel {0, 8, 9, 10}

    func testSteelPlateRingBoundaries() {
        XCTAssertEqual(Scoring.steelScore(hitRadiusMeters: 0), 10)
        XCTAssertEqual(Scoring.steelScore(hitRadiusMeters: 0.05), 10)
        XCTAssertEqual(Scoring.steelScore(hitRadiusMeters: 0.0501), 9)
        XCTAssertEqual(Scoring.steelScore(hitRadiusMeters: 0.10), 9)
        XCTAssertEqual(Scoring.steelScore(hitRadiusMeters: 0.1001), 8)
        XCTAssertEqual(Scoring.steelScore(hitRadiusMeters: 0.15), 8)
        XCTAssertEqual(Scoring.steelScore(hitRadiusMeters: 0.1501), 0, "off the 30 cm plate")
    }

    func testSteelScoresOnlyEverInAllowedSet() {
        for i in 0...400 {
            let s = Scoring.steelScore(hitRadiusMeters: Double(i) / 1000)
            XCTAssertTrue([0, 8, 9, 10].contains(s), "unexpected steel score \(s)")
        }
    }

    // MARK: - Bottles 15 / 10 / 5

    func testBottleHitScoresBySize() {
        XCTAssertEqual(Scoring.bottleScore(hitRadiusMeters: 0, target: .bottleSmall), 15)
        XCTAssertEqual(Scoring.bottleScore(hitRadiusMeters: 0, target: .bottleMedium), 10)
        XCTAssertEqual(Scoring.bottleScore(hitRadiusMeters: 0, target: .bottleLarge), 5)
    }

    func testBottleEdgeAndMiss() {
        for kind in [TargetKind.bottleSmall, .bottleMedium, .bottleLarge] {
            let r = kind.hitDiameterMeters / 2
            XCTAssertGreaterThan(Scoring.bottleScore(hitRadiusMeters: r, target: kind), 0, "\(kind) edge clip shatters")
            XCTAssertEqual(Scoring.bottleScore(hitRadiusMeters: r + 0.001, target: kind), 0, "\(kind) miss")
        }
        // A 4 cm offset misses the 7 cm beer bottle but shatters the wine bottle.
        XCTAssertEqual(Scoring.bottleScore(hitRadiusMeters: 0.04, target: .bottleSmall), 0)
        XCTAssertEqual(Scoring.bottleScore(hitRadiusMeters: 0.04, target: .bottleLarge), 5)
    }

    func testBottleScoreForNonBottleKindIsZero() {
        XCTAssertEqual(Scoring.bottleScore(hitRadiusMeters: 0, target: .olympic), 0)
    }

    // MARK: - Dispatch

    func testScoreDispatchesPerTargetKind() {
        let centre = HitPoint(xMeters: 0, yMeters: 0)
        XCTAssertEqual(Scoring.score(hit: centre, target: .olympic), 10)
        XCTAssertEqual(Scoring.score(hit: centre, target: .steelPlate), 10)
        XCTAssertEqual(Scoring.score(hit: centre, target: .bottleSmall), 15)
        XCTAssertEqual(Scoring.score(hit: centre, target: .bottleMedium), 10)
        XCTAssertEqual(Scoring.score(hit: centre, target: .bottleLarge), 5)
        for animal in [TargetKind.foamWhitetail, .foamElk, .foamTurkey, .foamBoar] {
            XCTAssertEqual(Scoring.score(hit: centre, target: animal), 11, "\(animal) X spot")
        }
        // 12 cm off-centre: olympic 9 ring, steel 8, turkey hide 0 (16 cm kill zone radius → 8 ring).
        let off = HitPoint(xMeters: 0.12, yMeters: 0)
        XCTAssertEqual(Scoring.score(hit: off, target: .olympic), Scoring.olympicScore(hitRadiusMeters: 0.12))
        XCTAssertEqual(Scoring.score(hit: off, target: .steelPlate), 8)
        XCTAssertEqual(Scoring.score(hit: off, target: .foamTurkey),
                       Scoring.animalScore(hitRadiusMeters: 0.12, target: .foamTurkey))
        XCTAssertEqual(Scoring.score(hit: off, target: .bottleLarge), 0)
    }

    func testAnimalRingBands() {
        let kz = TargetKind.foamElk.hitDiameterMeters / 2
        XCTAssertEqual(Scoring.animalScore(hitRadiusMeters: kz * 0.20, target: .foamElk), 10)
        XCTAssertEqual(Scoring.animalScore(hitRadiusMeters: kz * 0.50, target: .foamElk), 8)
        XCTAssertEqual(Scoring.animalScore(hitRadiusMeters: kz * 0.90, target: .foamElk), 5)
    }

    func testOlympicRingsDecreaseMonotonically() {
        var last = 11
        for i in 0...620 {
            let s = Scoring.olympicScore(hitRadiusMeters: Double(i) / 1000)
            XCTAssertLessThanOrEqual(s, last)
            last = s
        }
        XCTAssertEqual(Scoring.olympicScore(hitRadiusMeters: 0.10), 9)
    }

    // MARK: - Holdover

    func testNearestHoldoverPicksClosestHash() {
        func yd(_ y: Double) -> Double { y * 0.9144 }
        XCTAssertEqual(BulletPhysics.nearestHoldoverYards(forDistanceMeters: yd(100)), 100)
        XCTAssertEqual(BulletPhysics.nearestHoldoverYards(forDistanceMeters: yd(140)), 100)
        XCTAssertEqual(BulletPhysics.nearestHoldoverYards(forDistanceMeters: yd(160)), 200)
        XCTAssertEqual(BulletPhysics.nearestHoldoverYards(forDistanceMeters: yd(449)), 400)
        XCTAssertEqual(BulletPhysics.nearestHoldoverYards(forDistanceMeters: yd(551)), 600)
        XCTAssertEqual(BulletPhysics.nearestHoldoverYards(forDistanceMeters: yd(800)), 800)
        // Clamped to the tree's ends outside the station band.
        XCTAssertEqual(BulletPhysics.nearestHoldoverYards(forDistanceMeters: yd(20)), 100)
        XCTAssertEqual(BulletPhysics.nearestHoldoverYards(forDistanceMeters: yd(1200)), 800)
    }

    func testEveryGeneratedStationHasAHoldoverWithinFiftyYards() {
        let match = Match(format: .tournament, player1: .localGuest, player2: .localChallenger, rangeSeed: 31337)
        for station in RangeBuilder.stations(for: match) {
            let hash = BulletPhysics.nearestHoldoverYards(forDistanceMeters: station.distanceMeters)
            XCTAssertLessThanOrEqual(abs(Double(hash) - station.distanceMeters / 0.9144), 50.0001)
        }
    }

    // MARK: - Wind

    func testWindComponents() {
        let right = Wind(headingRadians: .pi / 2, speedMetersPerSecond: 4)
        XCTAssertEqual(right.lateralComponent, 4, accuracy: 1e-9)
        XCTAssertEqual(right.headOnComponent, 0, accuracy: 1e-9)

        let left = Wind(headingRadians: -.pi / 2, speedMetersPerSecond: 4)
        XCTAssertEqual(left.lateralComponent, -4, accuracy: 1e-9)

        let head = Wind(headingRadians: 0, speedMetersPerSecond: 3)
        XCTAssertEqual(head.lateralComponent, 0, accuracy: 1e-9)
        XCTAssertEqual(head.headOnComponent, 3, accuracy: 1e-9)

        let quarter = Wind(headingRadians: .pi / 4, speedMetersPerSecond: 2)
        XCTAssertEqual(quarter.lateralComponent, 2 * sin(Double.pi / 4), accuracy: 1e-9)
        XCTAssertEqual(quarter.headOnComponent, 2 * cos(Double.pi / 4), accuracy: 1e-9)
    }

    func testCompassLabelAtCardinalAndIntercardinalAngles() {
        let expected = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        for (i, label) in expected.enumerated() {
            let w = Wind(headingRadians: Double(i) * .pi / 4, speedMetersPerSecond: 1)
            XCTAssertEqual(w.compassLabel, label, "heading \(i * 45)°")
        }
    }

    func testCompassLabelNormalisesNegativeAndWrappedHeadings() {
        XCTAssertEqual(Wind(headingRadians: -.pi / 2, speedMetersPerSecond: 1).compassLabel, "W")
        XCTAssertEqual(Wind(headingRadians: 2 * .pi, speedMetersPerSecond: 1).compassLabel, "N")
        XCTAssertEqual(Wind(headingRadians: 5 * .pi / 2, speedMetersPerSecond: 1).compassLabel, "E")
        // 20° rounds to N, 25° rounds to NE (sector edges at ±22.5°).
        XCTAssertEqual(Wind(headingRadians: 20 * .pi / 180, speedMetersPerSecond: 1).compassLabel, "N")
        XCTAssertEqual(Wind(headingRadians: 25 * .pi / 180, speedMetersPerSecond: 1).compassLabel, "NE")
    }
}
