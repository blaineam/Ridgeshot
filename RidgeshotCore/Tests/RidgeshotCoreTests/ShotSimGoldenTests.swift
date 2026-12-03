import XCTest
@testable import RidgeshotCore

/// Replays the golden vectors emitted by `Tether/tools/golden-shooter-swift` (the same file
/// `Tether/crates/shooter-core/tests/golden.rs` replays in Rust, trimmed to Ridgeshot's
/// shots and playthroughs). Passing means the Swift `ShotSim` reaches the identical Shot,
/// bit for bit, as the Rust core the web client runs.
final class ShotSimGoldenTests: XCTestCase {

    private struct Golden: Decodable {
        let shots: [Vector]
        let plays: [[Vector]]
    }
    private struct Vector: Decodable {
        let seed: String
        let end: Int
        let shot: Int
        let stationJson: String
        let script: [ShotSegment]
        let fired: Bool
        let hit: [Double]
        let aim: [Double]
        let score: Int
        let hold: Double
        let aid: Int
        let shotJson: String?
    }

    private func load() throws -> Golden {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "shooter-golden", withExtension: "json"))
        return try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
    }

    private func replay(_ v: Vector) throws -> Shot? {
        let station = try JSONDecoder().decode(ShotStation.self, from: Data(v.stationJson.utf8))
        return ShotNet.replay(station: station, endIndex: v.end, shotIndex: v.shot,
                              seed: try XCTUnwrap(UInt64(v.seed)), script: v.script)
    }

    func testRecordedShotsMatchRustBitForBit() throws {
        let g = try load()
        XCTAssertGreaterThan(g.shots.count, 50)
        var fired = 0
        for v in g.shots {
            let s = try replay(v)
            if !v.fired { XCTAssertNil(s, "seed \(v.seed) should not fire"); continue }
            let shot = try XCTUnwrap(s, "seed \(v.seed) should fire")
            fired += 1
            XCTAssertEqual(shot.aimOffset.xMeters, v.aim[0], "aim x seed \(v.seed)")
            XCTAssertEqual(shot.aimOffset.yMeters, v.aim[1], "aim y seed \(v.seed)")
            XCTAssertEqual(shot.hitPoint.xMeters, v.hit[0], "hit x seed \(v.seed)")
            XCTAssertEqual(shot.hitPoint.yMeters, v.hit[1], "hit y seed \(v.seed)")
            XCTAssertEqual(shot.score, v.score)
            XCTAssertEqual(shot.holdSeconds, v.hold)
            XCTAssertEqual(shot.chosenHoldoverYards, v.aid)
        }
        XCTAssertGreaterThan(fired, 50)
    }

    func testPlaythroughShotJSONMatchesRust() throws {
        let g = try load()
        var n = 0
        for play in g.plays {
            for v in play {
                let want = try JSONDecoder().decode(Shot.self, from: Data(try XCTUnwrap(v.shotJson).utf8))
                XCTAssertEqual(try replay(v), want, "playthrough shot seed \(v.seed)")
                n += 1
            }
        }
        XCTAssertGreaterThan(n, 50)
    }

    func testScriptWireRoundTrip() {
        let seg = ShotSegment(n: 3, ax: 0.001, ay: -0.002, action: 2, aid: 400)
        XCTAssertEqual(ShotSegment(wire: seg.wireArray), seg)
    }
}
