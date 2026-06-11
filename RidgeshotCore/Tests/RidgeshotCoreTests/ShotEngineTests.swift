//
//  ShotEngineTests.swift
//  RidgeshotCoreTests
//
//  Hermetic tests for the live shot loop: SwayCalculator invariants and the
//  ShotEngine raise → hold → fire state machine. No UI, no timers beyond
//  ShotEngine's own Date()-based tick (driven in a tight bounded loop with a
//  near-instant ShotConfig so the whole cycle finishes in milliseconds).
//

import XCTest
@testable import RidgeshotCore

final class ShotEngineTests: XCTestCase {

    private static func station(distanceMeters: Double = 100.0 * 0.9144) -> ShotStation {
        ShotStation(
            distanceMeters: distanceMeters,
            target: .steelPlate,
            wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
            sceneTheme: SceneTheme.allCases[0]
        )
    }

    // MARK: - SwayCalculator invariants

    /// reset(forDistanceMeters:) must pick a per-shot anchor 1–2% of the
    /// target distance off the bullseye (the distance-scaled "instant
    /// tap-release can't score a bullseye" rule) and start the position there.
    func testSwayResetPicksDistanceScaledAnchor() {
        let sway = SwayCalculator()
        let distance = 100.0 * 0.9144
        for _ in 0..<50 {
            sway.reset(forDistanceMeters: distance)
            let mag = (sway.currentOffset.x * sway.currentOffset.x
                       + sway.currentOffset.y * sway.currentOffset.y).squareRoot()
            XCTAssertGreaterThanOrEqual(mag, distance * 0.010 - 1e-9)
            XCTAssertLessThanOrEqual(mag, distance * 0.020 + 1e-9)
        }
    }

    /// The random walk must stay finite and inside the documented clamp
    /// (max(amplitude*4, 0.6)). Runs 12 simulated seconds — past the 9 s
    /// overhold threshold — so the fatigue ramp AND the Poisson muscle-jerk
    /// branch both execute (the chance of zero jerks in a run is < 0.5%).
    func testSwayStepStaysFiniteAndClampedThroughOverhold() {
        let sway = SwayCalculator()
        sway.reset(forDistanceMeters: 10)   // anchor 10-20 cm, near the clamp
        var hold = 0.0
        let dt = 1.0 / 60.0
        for _ in 0..<720 {   // 12 simulated seconds at full hold
            hold += dt
            let p = sway.step(dt: dt, holdSeconds: hold)
            XCTAssertTrue(p.x.isFinite && p.y.isFinite)
            let mag = (p.x * p.x + p.y * p.y).squareRoot()
            XCTAssertLessThanOrEqual(mag, 5.0)
        }
    }

    // MARK: - ShotEngine state machine

    @MainActor
    func testBeginAimSeedsAnchorOffsetAndEntersRaising() {
        let engine = ShotEngine(station: Self.station(), endIndex: 0, shotIndex: 0)
        XCTAssertEqual(engine.stage, .idle)
        engine.beginAim()
        XCTAssertEqual(engine.stage, .raising(power: 0))
        // sightOffset must already carry the sway anchor (non-zero) so an
        // instant trigger break can't land a perfect bullseye.
        let mag = (engine.sightOffset.x * engine.sightOffset.x
                   + engine.sightOffset.y * engine.sightOffset.y).squareRoot()
        XCTAssertGreaterThan(mag, 0.0)
    }

    @MainActor
    func testFireWhileStillRaisingCancelsShot() {
        let engine = ShotEngine(station: Self.station(), endIndex: 0, shotIndex: 0)
        engine.beginAim()
        let shot = engine.fire()
        XCTAssertNil(shot, "Breaking the shot before settle is a let-down, not a shot")
        XCTAssertEqual(engine.stage, .idle)
        XCTAssertNil(engine.completedShot)
    }

    @MainActor
    func testFullCycleProducesScoredShot() {
        // Near-instant raise so the bounded tick loop reaches holding fast.
        let config = ShotConfig(aimRampDuration: 0.0005)
        let engine = ShotEngine(station: Self.station(), endIndex: 2, shotIndex: 1, config: config)
        engine.beginAim()
        var spins = 0
        while case .raising = engine.stage {
            usleep(300)      // give Date()-based dt something to measure
            engine.tick()
            spins += 1
            XCTAssertLessThan(spins, 10_000, "never reached holding stage")
        }
        guard case .holding = engine.stage else {
            return XCTFail("expected holding, got \(engine.stage)")
        }
        guard let shot = engine.fire() else {
            return XCTFail("firing while holding must produce a Shot")
        }
        XCTAssertEqual(shot.endIndex, 2)
        XCTAssertGreaterThanOrEqual(shot.score, 0)
        XCTAssertEqual(engine.completedShot, shot)
    }
}
