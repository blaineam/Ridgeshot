import XCTest
import RidgeshotCore
@testable import Ridgeshot

/// Tracer colours, units formatting, aim calibration and the iMessage
/// screenshot stubs.
@MainActor
final class PresentationHelpersTests: XCTestCase {

    // MARK: - BulletTrailColor

    func testDifferentFromNeverReturnsItsInput() {
        for colour in BulletTrailColor.allCases {
            for _ in 0..<40 {
                XCTAssertNotEqual(BulletTrailColor.differentFrom(colour), colour)
            }
        }
    }

    func testDifferentFromCanReachEveryOtherColour() {
        var seen = Set<BulletTrailColor>()
        for _ in 0..<400 { seen.insert(BulletTrailColor.differentFrom(.amber)) }
        // Random opponent colours are always free ones: a paid tracer is never handed out.
        XCTAssertEqual(seen, Set(BulletTrailColor.freeCases).subtracting([.amber]))
    }

    func testStampDistinctColoursEvenWhenBothStartEqual() {
        for _ in 0..<50 {
            var p1 = Player(id: "a", displayName: "A", trailColorRaw: "green")
            var p2 = Player(id: "b", displayName: "B", trailColorRaw: "green")
            BulletTrailColor.stampDistinctColors(p1: &p1, p2: &p2)
            XCTAssertNotEqual(p1.trailColorRaw, p2.trailColorRaw)
            XCTAssertEqual(p1.trailColorRaw, BulletTrailColor.current().rawValue,
                           "P1 keeps the device preference")
        }
    }

    func testForPlayerFallsBackToAmber() {
        XCTAssertEqual(BulletTrailColor.forPlayer(Player(id: "x", displayName: "x", trailColorRaw: "blue")), .blue)
        XCTAssertEqual(BulletTrailColor.forPlayer(Player(id: "x", displayName: "x", trailColorRaw: "plaid")), .amber)
    }

    func testRawValuesArePinnedStorageKeys() {
        XCTAssertEqual(BulletTrailColor.allCases.map(\.rawValue), ["amber", "green", "red", "white", "blue", "orange", "teal", "pink", "gold", "cyan"])
    }

    // MARK: - Units

    private func units(_ u: DistanceUnits) -> UnitsPreference {
        let saved = UserDefaults.standard.string(forKey: UnitsPreference.key)
        let pref = UnitsPreference()
        pref.units = u
        // Restore whatever the host had so tests don't leak a preference.
        if let saved { UserDefaults.standard.set(saved, forKey: UnitsPreference.key) }
        else { UserDefaults.standard.removeObject(forKey: UnitsPreference.key) }
        return pref
    }

    func testDistanceFormatting() {
        let imp = units(.imperial)
        XCTAssertEqual(imp.formatDistance(meters: 18.29), "20 yd")
        XCTAssertEqual(imp.formatDistance(meters: 731.52), "800 yd")
        XCTAssertEqual(imp.formatDistance(meters: 91.44), "100 yd")
        let met = units(.metric)
        XCTAssertEqual(met.formatDistance(meters: 18.29), "18 m")
        XCTAssertEqual(met.formatDistance(meters: 731.52), "732 m")
    }

    func testWindFormatting() {
        let imp = units(.imperial)
        XCTAssertEqual(imp.formatWindSpeed(metersPerSecond: 1), "2.2")
        XCTAssertEqual(imp.formatWindSpeed(metersPerSecond: 5), "11.2")
        XCTAssertEqual(imp.windSpeedUnitLabel, "mph")
        let met = units(.metric)
        XCTAssertEqual(met.formatWindSpeed(metersPerSecond: 5), "5.0")
        XCTAssertEqual(met.windSpeedUnitLabel, "m/s")
        XCTAssertEqual(DistanceUnits.imperial.unitLabel, "yd")
        XCTAssertEqual(DistanceUnits.metric.unitLabel, "m")
    }

    func testUnitsChoicePersists() {
        let saved = UserDefaults.standard.string(forKey: UnitsPreference.key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: UnitsPreference.key) }
            else { UserDefaults.standard.removeObject(forKey: UnitsPreference.key) }
        }
        let a = UnitsPreference()
        a.units = .metric
        XCTAssertEqual(UnitsPreference().units, .metric)
        a.units = .imperial
        XCTAssertEqual(UnitsPreference().units, .imperial)
    }

    // MARK: - AimCalibration

    func testFOVSpansEightToFiftyX() {
        XCTAssertEqual(AimCalibration.holdingFOVDegrees(forDistanceMeters: 100 * 0.9144), 60.0 / 8, accuracy: 1e-9)
        XCTAssertEqual(AimCalibration.holdingFOVDegrees(forDistanceMeters: 800 * 0.9144), 60.0 / 50, accuracy: 1e-9)
        // Clamped outside the station band.
        XCTAssertEqual(AimCalibration.holdingFOVDegrees(forDistanceMeters: 10),
                       AimCalibration.holdingFOVDegrees(forDistanceMeters: 100 * 0.9144), accuracy: 1e-12)
    }

    func testBottleModeZoomsAnExtraTwoPointFourX() {
        for yards in stride(from: 100.0, through: 800.0, by: 50.0) {
            let d = yards * 0.9144
            let base = AimCalibration.holdingFOVDegrees(forDistanceMeters: d, target: .olympic)
            XCTAssertEqual(base, AimCalibration.holdingFOVDegrees(forDistanceMeters: d), accuracy: 1e-12)
            for bottle in [TargetKind.bottleSmall, .bottleMedium, .bottleLarge] {
                XCTAssertEqual(AimCalibration.holdingFOVDegrees(forDistanceMeters: d, target: bottle),
                               base / 2.4, accuracy: 1e-9)
            }
            for other in [TargetKind.steelPlate, .foamBoar] {
                XCTAssertEqual(AimCalibration.holdingFOVDegrees(forDistanceMeters: d, target: other), base, accuracy: 1e-12)
            }
        }
    }

    func testMetersPerPointMatchesFOVMathAndIsFinerForBottles() {
        let w = 430.0
        for yards in stride(from: 100.0, through: 800.0, by: 100.0) {
            let d = yards * 0.9144
            let fov = AimCalibration.holdingFOVDegrees(forDistanceMeters: d)
            let expected = d / w * 2 * tan(fov * .pi / 180 / 2)
            XCTAssertEqual(AimCalibration.metersPerPoint(forDistanceMeters: d, screenWidth: w), expected, accuracy: 1e-12)
            XCTAssertLessThan(AimCalibration.metersPerPoint(forDistanceMeters: d, screenWidth: w, target: .bottleSmall),
                              AimCalibration.metersPerPoint(forDistanceMeters: d, screenWidth: w))
            // Wider screens (iPad) → finer meters per point.
            XCTAssertLessThan(AimCalibration.metersPerPoint(forDistanceMeters: d, screenWidth: 1024),
                              AimCalibration.metersPerPoint(forDistanceMeters: d, screenWidth: w))
        }
    }

    func testMetersPerPointStaysPositiveAndBoundedAcrossRange() {
        // FOV narrows as distance grows, so mPerPoint must stay in a tight
        // band — that's what keeps a 1.22 m boss readable at 100 and 800 yd.
        let w = 430.0
        let values = stride(from: 100.0, through: 800.0, by: 10.0).map {
            AimCalibration.metersPerPoint(forDistanceMeters: $0 * 0.9144, screenWidth: w)
        }
        XCTAssertTrue(values.allSatisfy { $0 > 0 })
        let bossPoints = values.map { 1.22 / $0 }
        XCTAssertGreaterThan(bossPoints.min()!, 25, "boss shrinks below readable size")
    }

    // MARK: - iMessage screenshot stubs

    func testStubModesRoundTrip() {
        for raw in ["landing-take-turn", "expanded-gameplay", "in-progress-bubble", "game-over-bubble", "new-challenge"] {
            XCTAssertEqual(IMessageScreenshotStub.Mode(rawValue: raw)?.rawValue, raw)
        }
    }

    func testSyntheticInProgressMatchIsPlayableAndRecipientsTurn() {
        let m = IMessageScreenshotStub.syntheticInProgressMatch()
        XCTAssertEqual(m.outcome, .inProgress)
        XCTAssertEqual(m.score(for: .one), 21)
        XCTAssertEqual(m.score(for: .two), 13)
        XCTAssertEqual(m.currentShooter, .two)
        XCTAssertNotNil(MatchEngine.currentStation(for: m), "the expanded-gameplay frame needs a station")
        XCTAssertFalse(m.containsAnimalTargets, "store shots must stay un-gated")
        XCTAssertEqual(MatchPayloadCodec.decode(MatchPayloadCodec.encode(m)), m)
    }

    func testSyntheticGameOverMatchWinnerAgreesWithEngine() {
        let stub = IMessageScreenshotStub.syntheticGameOverMatch()
        XCTAssertEqual(stub.outcome, .player1Won)
        XCTAssertGreaterThan(stub.score(for: .one), stub.score(for: .two))
        // Replaying the stub's shots through the real engine produces the
        // same winner, so the bubble never shows an impossible result.
        var replay = Match(format: stub.format, player1: stub.player1, player2: stub.player2,
                           targetMode: stub.targetMode, rangeSeed: stub.rangeSeed)
        let p1 = stub.shotsByPlayer[.one] ?? []
        let p2 = stub.shotsByPlayer[.two] ?? []
        var i = 0
        while !replay.isComplete && i < max(p1.count, p2.count) {
            replay = MatchEngine.recordShot(p1[i], in: replay)
            if !replay.isComplete { replay = MatchEngine.recordShot(p2[i], in: replay) }
            i += 1
        }
        XCTAssertEqual(replay.outcome, stub.outcome)
        let encoded = MatchPayloadCodec.encode(stub)
        XCTAssertTrue(encoded.hasPrefix("z."))
        XCTAssertEqual(MatchPayloadCodec.decode(encoded), stub)
    }
}

// MARK: - PlayLayout (wide-canvas decision + close-button insets)

final class PlayLayoutTests: XCTestCase {
    func testWideCanvasesUseTwoColumns() {
        // iPhone Duo opened inner panel, iPad landscape (11" / 13"), iPad mini landscape.
        for size in [CGSize(width: 951, height: 669), CGSize(width: 1194, height: 834),
                     CGSize(width: 1366, height: 1024), CGSize(width: 1133, height: 744)] {
            XCTAssertTrue(PlayLayout.isWide(size), "\(size)")
        }
    }

    func testPhonesPortraitAndFoldedCoverStayStacked() {
        // iPhone portrait/landscape, iPad portrait, Duo folded cover, near-square split view.
        for size in [CGSize(width: 393, height: 852), CGSize(width: 852, height: 393),
                     CGSize(width: 834, height: 1194), CGSize(width: 466, height: 678),
                     CGSize(width: 700, height: 600)] {
            XCTAssertFalse(PlayLayout.isWide(size), "\(size)")
        }
    }

    func testCloseButtonInsetAndHUDClearance() {
        let phone = CGSize(width: 393, height: 852)
        let duo = CGSize(width: 951, height: 669)
        XCTAssertEqual(PlayLayout.closeLeading(phone), 12)
        XCTAssertGreaterThan(PlayLayout.closeLeading(duo), PlayLayout.closeLeading(phone))
        XCTAssertGreaterThan(PlayLayout.closeTop(duo), PlayLayout.closeTop(phone))
        for size in [phone, duo] {
            XCTAssertEqual(PlayLayout.hudLeading(size),
                           PlayLayout.closeLeading(size) + 32 + 12)
        }
    }
}
