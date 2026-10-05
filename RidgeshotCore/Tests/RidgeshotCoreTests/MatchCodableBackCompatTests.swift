import XCTest
@testable import RidgeshotCore

/// Decoding of legacy `Match` / `Player` payloads. In-flight Game Center
/// matches and old iMessage bubbles carry JSON from earlier builds; a
/// decode failure hard-blocks the player from resuming.
final class MatchCodableBackCompatTests: XCTestCase {

    private let matchId = "6F1B2C3D-4E5F-4A1B-8C2D-3E4F5A6B7C8D"

    /// A Match JSON as an older build wrote it. `targetModeFragment` is
    /// spliced in verbatim (pass "" to omit the key entirely).
    private func legacyMatchJSON(targetModeFragment: String,
                                 originatorFragment: String = "",
                                 player2Fragment: String? = nil) -> Data {
        let p2 = player2Fragment ?? """
        {"id":"p2","displayName":"Bob","avatarSymbol":"person","rifleColorHex":"2E63C8","trailColorRaw":"green"}
        """
        let json = """
        {
          "id":"\(matchId)",
          "format":"classic",
          "player1":{"id":"p1","displayName":"Alice","avatarSymbol":"person","rifleColorHex":"C03030"},
          "player2":\(p2),
          "endIndex":2,
          "shotIndex":1,
          "currentShooter":"two",
          "shotsByPlayer":["one",[],"two",[]],
          "outcome":"inProgress",
          "rangeSeed":42
          \(targetModeFragment)
          \(originatorFragment)
        }
        """
        return Data(json.utf8)
    }

    func testLegacyStandardTargetModeDecodesAsOlympic() throws {
        let m = try JSONDecoder().decode(Match.self, from: legacyMatchJSON(targetModeFragment: #","targetMode":"standard""#))
        XCTAssertEqual(m.targetMode, .olympic)
        XCTAssertEqual(m.id.uuidString, matchId)
        XCTAssertEqual(m.endIndex, 2)
        XCTAssertEqual(m.shotIndex, 1)
        XCTAssertEqual(m.currentShooter, .two)
        XCTAssertEqual(m.rangeSeed, 42)
    }

    func testMissingTargetModeDecodesAsOlympic() throws {
        let m = try JSONDecoder().decode(Match.self, from: legacyMatchJSON(targetModeFragment: ""))
        XCTAssertEqual(m.targetMode, .olympic)
    }

    func testUnknownTargetModeDoesNotThrow() throws {
        let m = try JSONDecoder().decode(Match.self, from: legacyMatchJSON(targetModeFragment: #","targetMode":"lasers""#))
        XCTAssertEqual(m.targetMode, .olympic)
    }

    func testKnownTargetModeIsKept() throws {
        let m = try JSONDecoder().decode(Match.self, from: legacyMatchJSON(targetModeFragment: #","targetMode":"bottleBlast""#))
        XCTAssertEqual(m.targetMode, .bottleBlast)
    }

    func testMissingOriginatorIdDecodesAsNil() throws {
        let m = try JSONDecoder().decode(Match.self, from: legacyMatchJSON(targetModeFragment: ""))
        XCTAssertNil(m.iMessageOriginatorId)
    }

    func testOriginatorIdIsDecodedWhenPresent() throws {
        let m = try JSONDecoder().decode(Match.self, from: legacyMatchJSON(
            targetModeFragment: #","targetMode":"steelOnly""#,
            originatorFragment: #","iMessageOriginatorId":"ABC-123""#))
        XCTAssertEqual(m.iMessageOriginatorId, "ABC-123")
        XCTAssertEqual(m.targetMode, .steelOnly)
    }

    func testPlayerWithoutTrailColorDefaultsToAmber() throws {
        let m = try JSONDecoder().decode(Match.self, from: legacyMatchJSON(targetModeFragment: ""))
        XCTAssertEqual(m.player1.trailColorRaw, "amber", "absent field falls back to amber")
        XCTAssertEqual(m.player2.trailColorRaw, "green", "present field must be kept")
        XCTAssertEqual(m.player1.rifleColorHex, "C03030")
    }

    func testMissingRequiredFieldStillThrows() {
        // Back-compat is for OPTIONAL fields only — a payload without an
        // id is corrupt and must not decode into a bogus match.
        let json = Data(#"{"format":"classic"}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(Match.self, from: json))
    }

    func testModernRoundTripPreservesEverything() throws {
        var m = Match(format: .tournament,
                      player1: Player(id: "x", displayName: "X", trailColorRaw: "blue"),
                      player2: Player(id: "y", displayName: "Y", trailColorRaw: "red"),
                      targetMode: .animalsOnly, rangeSeed: 99,
                      iMessageOriginatorId: "orig")
        m.shotsByPlayer[.one] = [Shot(endIndex: 0, shotIndex: 0,
                                      station: ShotStation(distanceMeters: 300, target: .foamBoar,
                                                           wind: Wind(headingRadians: 1, speedMetersPerSecond: 2),
                                                           sceneTheme: .desertCanyon, timeOfDay: .sunset, weather: .snow),
                                      chosenHoldoverYards: 300,
                                      aimOffset: AimOffset(xMeters: 0.1, yMeters: -0.2),
                                      hitPoint: HitPoint(xMeters: 0.01, yMeters: 0.02),
                                      score: 11, holdSeconds: 2.5)]
        m.outcome = .player1Won
        let decoded = try JSONDecoder().decode(Match.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(decoded, m)
    }
}
