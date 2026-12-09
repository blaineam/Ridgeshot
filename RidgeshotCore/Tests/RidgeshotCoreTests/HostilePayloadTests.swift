import XCTest
@testable import RidgeshotCore

/// Hostile-payload hardening: peer-controlled Match / script data must be
/// rejected (nil / throw), never trap or spin.
final class HostilePayloadTests: XCTestCase {

    private func matchJSON(endIndex: Int = 0, shotIndex: Int = 0, extra: String = "") -> Data {
        let m = Match(format: .quickfire, player1: .localGuest, player2: .localChallenger)
        var obj = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as! [String: Any]
        obj["endIndex"] = endIndex
        obj["shotIndex"] = shotIndex
        _ = extra
        return try! JSONSerialization.data(withJSONObject: obj)
    }

    func testValidMatchStillDecodes() {
        XCTAssertNoThrow(try JSONDecoder().decode(Match.self, from: matchJSON()))
    }

    func testHugeAndNegativeIndicesAreRejected() {
        for (e, s) in [(Int.max, 0), (0, Int.max), (-1, 0), (0, -1), (0, 3), (1_000, 0)] {
            XCTAssertThrowsError(try JSONDecoder().decode(Match.self, from: matchJSON(endIndex: e, shotIndex: s)),
                                 "endIndex \(e) shotIndex \(s)")
        }
    }

    func testWireSegmentRejectsTrappingDoubles() {
        XCTAssertNil(ShotSegment(wire: [1e300, 0, 0, 0, 0]))
        XCTAssertNil(ShotSegment(wire: [.nan, 0, 0, 0, 0]))
        XCTAssertNil(ShotSegment(wire: [1, 0, 0, 1e300, 0]))
        XCTAssertNil(ShotSegment(wire: [1, 0, 0, 0, .infinity]))
        XCTAssertNil(ShotSegment(wire: [1, 1e9, 0, 0, 0]))
        XCTAssertNotNil(ShotSegment(wire: [30, 0.05, -0.02, 0, 60]))
    }

    func testReplayBoundsWork() {
        let station = ShotStation(distanceMeters: 200, target: .olympic,
                                  wind: Wind(headingRadians: 0, speedMetersPerSecond: 0),
                                  sceneTheme: .alpineMeadow, timeOfDay: .noon, weather: .clear)
        // Never fires, absurd length: must return promptly with nil.
        let spin = [ShotSegment(n: Int(Int32.max), ax: 0, ay: 0, action: 0, aid: 0)]
        XCTAssertNil(ShotNet.replay(station: station, endIndex: 0, shotIndex: 0, seed: 1, script: spin))
        let nan = [ShotSegment(n: 1, ax: .nan, ay: 0, action: 1, aid: 0)]
        XCTAssertNil(ShotNet.replay(station: station, endIndex: 0, shotIndex: 0, seed: 1, script: nan))
    }

    func testOlympicScoreNaNDoesNotTrap() {
        XCTAssertEqual(Scoring.olympicScore(hitRadiusMeters: .nan), 0)
    }
}
