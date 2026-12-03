import XCTest
@testable import RidgeshotCore

/// The cross-play engine mode must produce a Shot that an opponent can reproduce
/// from nothing but (station, shot seed, recorded script).
@MainActor
final class DeterministicShotEngineTests: XCTestCase {

    private let station = ShotStation(
        distanceMeters: 300, target: .olympic,
        wind: Wind(headingRadians: .pi / 2, speedMetersPerSecond: 3), sceneTheme: .alpineMeadow)

    private func spin(_ engine: ShotEngine, seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            engine.tick()
            RunLoop.current.run(until: Date().addingTimeInterval(0.004))
        }
    }

    func testRecordedScriptReproducesTheShot() throws {
        let seed: UInt64 = 0xDEADBEEF
        let engine = ShotEngine(station: station, endIndex: 1, shotIndex: 2, deterministicSeed: seed)
        engine.beginAim()
        spin(engine, seconds: 0.6)
        engine.aimAdjustTarget = SIMD2(0.12, -0.05)
        engine.chosenHoldoverYards = 300
        spin(engine, seconds: 0.8)
        let shot = try XCTUnwrap(engine.fire())
        XCTAssertEqual(engine.stage, .fired)
        XCTAssertFalse(engine.recordedScript.isEmpty)
        XCTAssertEqual(engine.recordedScript.first?.action, 1)
        XCTAssertEqual(engine.recordedScript.last?.action, 2)
        let replayed = ShotNet.replay(station: station, endIndex: 1, shotIndex: 2, seed: seed, script: engine.recordedScript)
        XCTAssertEqual(replayed, shot)
        XCTAssertEqual(shot.chosenHoldoverYards, 300)
    }

    func testReleaseWhileShoulderingFiresNothing() {
        let engine = ShotEngine(station: station, endIndex: 0, shotIndex: 0, deterministicSeed: 7)
        engine.beginAim()
        spin(engine, seconds: 0.1)
        XCTAssertNil(engine.fire())
        XCTAssertEqual(engine.stage, .idle)
    }

    func testSameScriptSameShotAcrossRuns() throws {
        let script = [ShotSegment(n: 1, ax: 0, ay: 0, action: 1, aid: 0),
                      ShotSegment(n: 90, ax: 0.05, ay: 0.02, action: 0, aid: 0),
                      ShotSegment(n: 1, ax: 0.05, ay: 0.02, action: 2, aid: 0)]
        let a = ShotNet.replay(station: station, endIndex: 0, shotIndex: 0, seed: 42, script: script)
        let b = ShotNet.replay(station: station, endIndex: 0, shotIndex: 0, seed: 42, script: script)
        XCTAssertNotNil(a)
        XCTAssertEqual(a, b)
    }
}
