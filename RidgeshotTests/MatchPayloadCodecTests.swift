import XCTest
import RidgeshotCore
@testable import Ridgeshot

/// The iMessage transport codec: LZFSE + `z.` prefix, legacy raw-JSON
/// base64 fallback, nil on corrupt input.
final class MatchPayloadCodecTests: XCTestCase {

    func testFullClassicMatchRoundTripsThroughCompressedForm() throws {
        let match = Fixtures.match(format: .classic, targetMode: .steelOnly,
                                   shotsPerPlayer: 30, originator: "imsg-originator-1")
        XCTAssertEqual(match.shotsTaken(by: .one) + match.shotsTaken(by: .two), 60)

        let encoded = MatchPayloadCodec.encode(match)
        XCTAssertTrue(encoded.hasPrefix("z."), "a 60-shot match must be compressed")

        let rawBase64 = try JSONEncoder().encode(match).base64EncodedString()
        XCTAssertLessThan(encoded.count, rawBase64.count, "compressed payload must be smaller than raw")

        let decoded = try XCTUnwrap(MatchPayloadCodec.decode(encoded))
        XCTAssertEqual(decoded, match)
        XCTAssertEqual(decoded.targetMode, .steelOnly)
        XCTAssertEqual(decoded.iMessageOriginatorId, "imsg-originator-1")
    }

    func testLegacyRawJSONBase64PayloadStillDecodes() throws {
        let match = Fixtures.match(format: .quickfire, targetMode: .bottleBlast, shotsPerPlayer: 2)
        let legacy = try JSONEncoder().encode(match).base64EncodedString()
        XCTAssertFalse(legacy.hasPrefix("z."))
        XCTAssertEqual(MatchPayloadCodec.decode(legacy), match)
    }

    func testOutputIsDecodableForEveryFormatAndMode() {
        for format in MatchFormat.allCases {
            for mode in TargetMode.allCases {
                let total = format.endsCount * format.shotsPerEnd
                for shots in [0, total] {
                    let m = Fixtures.match(format: format, targetMode: mode, shotsPerPlayer: shots)
                    XCTAssertEqual(MatchPayloadCodec.decode(MatchPayloadCodec.encode(m)), m,
                                   "\(format)/\(mode)/\(shots)")
                }
            }
        }
    }

    func testFullTournamentPayloadFitsTheBubbleBudget() {
        // 10 ends × 3 shots × 2 players, with long display names.
        let m = Fixtures.match(
            format: .tournament, targetMode: .animalsOnly, shotsPerPlayer: 30,
            originator: UUID().uuidString,
            player1: Player(id: UUID().uuidString, displayName: String(repeating: "Ä", count: 40)),
            player2: Player(id: UUID().uuidString, displayName: String(repeating: "B", count: 40)))
        let encoded = MatchPayloadCodec.encode(m)
        // URL-escaped size is what actually rides in the MSMessage URL.
        var comps = URLComponents()
        comps.queryItems = [URLQueryItem(name: "payload", value: encoded)]
        let urlLength = comps.percentEncodedQuery?.count ?? .max
        XCTAssertLessThan(urlLength, 16 * 1024, "payload \(urlLength) B blows the ~16 KB budget")
    }

    func testGarbageReturnsNil() {
        XCTAssertNil(MatchPayloadCodec.decode(""))
        XCTAssertNil(MatchPayloadCodec.decode("not base64 at all!!"))
        XCTAssertNil(MatchPayloadCodec.decode("z."))
        XCTAssertNil(MatchPayloadCodec.decode("z.!!!"))
        // Valid base64, but of non-Match JSON.
        XCTAssertNil(MatchPayloadCodec.decode(Data(#"{"hello":"world"}"#.utf8).base64EncodedString()))
    }

    func testTruncatedPayloadsReturnNil() {
        let encoded = MatchPayloadCodec.encode(Fixtures.match(shotsPerPlayer: 30))
        XCTAssertTrue(encoded.hasPrefix("z."))
        // Cut on a 4-char boundary so the base64 itself is still valid —
        // the failure has to come from the LZFSE / JSON layer.
        let body = encoded.dropFirst(2)
        let cut = (body.count / 2) / 4 * 4
        XCTAssertNil(MatchPayloadCodec.decode("z." + body.prefix(cut)))
        let legacy = (try? JSONEncoder().encode(Fixtures.match(shotsPerPlayer: 3)).base64EncodedString()) ?? ""
        XCTAssertNil(MatchPayloadCodec.decode(String(legacy.prefix(legacy.count / 2 / 4 * 4))))
    }

    func testCorruptCompressedBodyReturnsNil() throws {
        let encoded = MatchPayloadCodec.encode(Fixtures.match(shotsPerPlayer: 30))
        var bytes = try XCTUnwrap(Data(base64Encoded: String(encoded.dropFirst(2))))
        // Flip bytes in the middle of the LZFSE stream.
        for i in stride(from: bytes.count / 3, to: bytes.count * 2 / 3, by: 7) {
            bytes[i] ^= 0xA5
        }
        XCTAssertNil(MatchPayloadCodec.decode("z." + bytes.base64EncodedString()))
    }

    func testLegacyPayloadMislabelledAsCompressedIsRejected() throws {
        // Raw JSON behind the `z.` marker is not LZFSE — must not crash or decode.
        let raw = try JSONEncoder().encode(Fixtures.match(shotsPerPlayer: 1)).base64EncodedString()
        XCTAssertNil(MatchPayloadCodec.decode("z." + raw))
    }
}
