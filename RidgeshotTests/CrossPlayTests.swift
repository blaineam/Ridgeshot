import XCTest
import TetherKit
import RidgeshotCore
@testable import Ridgeshot

/// Invite-by-link wire format (must match `Tether/web/public/shooter/engine.js`) and the
/// guards that make an opponent's shot trustworthy: it is re-simulated from its script.
@MainActor
final class CrossPlayTests: XCTestCase {

    // MARK: wire

    private func json(_ m: ShooterMsg) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as? [String: Any])
    }

    func testEncodesTheWebWireShape() throws {
        let hello = try json(.hello(name: "Ann"))
        XCTAssertEqual(hello["k"] as? String, "shooter")
        XCTAssertEqual(hello["t"] as? String, "hello")
        XCTAssertEqual(hello["name"] as? String, "Ann")

        let shot = try json(.shot(script: [ShotSegment(n: 3, ax: 0.001, ay: -0.002, action: 2, aid: 400)], shot: "{}"))
        XCTAssertEqual(shot["t"] as? String, "shot")
        XCTAssertEqual(shot["shot"] as? String, "{}")
        let script = try XCTUnwrap(shot["script"] as? [[Double]])
        XCTAssertEqual(script, [[3, 0.001, -0.002, 2, 400]])

        let start = try json(.start(game: "ridgeshot", match: "{\"x\":1}"))
        XCTAssertEqual(start["game"] as? String, "ridgeshot")
        XCTAssertEqual(start["match"] as? String, "{\"x\":1}")
        XCTAssertEqual(try json(.rematch)["t"] as? String, "rematch")
    }

    func testDecodesWebMessagesAndToleratesUnknown() throws {
        let d = JSONDecoder()
        let web = #"{"k":"shooter","t":"shot","script":[[1,0,0,1,0],[29,0,0.029,0,0],[1,0,0.029,2,0]],"shot":"{\"score\":0}"}"#
        guard case .shot(let script, let shot) = try d.decode(ShooterMsg.self, from: Data(web.utf8)) else { return XCTFail() }
        XCTAssertEqual(script.map(\.n), [1, 29, 1])
        XCTAssertEqual(script.map(\.action), [1, 0, 2])
        XCTAssertEqual(shot, "{\"score\":0}")
        XCTAssertEqual(try d.decode(ShooterMsg.self, from: Data(#"{"k":"shooter","t":"hello","name":"Bo"}"#.utf8)), .hello(name: "Bo"))
        XCTAssertEqual(try d.decode(ShooterMsg.self, from: Data(#"{"k":"shooter","t":"zzz"}"#.utf8)), .unknown("zzz"))
        XCTAssertEqual(try d.decode(ShooterMsg.self, from: Data(#"{"k":"other","t":"hello"}"#.utf8)), .unknown("?"))
    }

    // MARK: model

    private func makeGuestModel() -> (CrossPlayModel, started: () -> Match?, updated: () -> [Match]) {
        let lobby = Lobby(baseURL: URL(string: "https://example.invalid")!, displayName: "Guest", invitePath: "/shooter/")
        let model = CrossPlayModel(displayName: "Guest", localPlayer: .localGuest, format: .quickfire,
                                   targetMode: .olympic, isAdultVerified: { true }, lobby: lobby)
        var started: Match?
        var updated: [Match] = []
        model.onMatchStarted = { started = $0 }
        model.onMatchUpdated = { updated.append($0) }
        return (model, { started }, { updated })
    }

    private func hostMatch() -> Match {
        Match(format: .quickfire, player1: Player(id: "tether.one", displayName: "Host"),
              player2: Player(id: "tether.two", displayName: "Guest"), targetMode: .olympic, rangeSeed: 424242)
    }

    /// A genuine shot by `slot` at the match's current station, with the script that produced it.
    private func shoot(_ m: Match) throws -> (Shot, [ShotSegment]) {
        let script = [ShotSegment(n: 1, ax: 0, ay: 0, action: 1, aid: 0),
                      ShotSegment(n: 70, ax: 0.01, ay: -0.01, action: 0, aid: 0),
                      ShotSegment(n: 1, ax: 0.01, ay: -0.01, action: 2, aid: 0)]
        let shot = try XCTUnwrap(ShotNet.replay(
            station: try XCTUnwrap(MatchEngine.currentStation(for: m)), endIndex: m.endIndex,
            shotIndex: m.shotIndex, seed: ShotNet.shotSeed(for: m), script: script))
        return (shot, script)
    }

    func testGuestStartsAndAcceptsAVerifiedOpponentShot() throws {
        let (model, started, updated) = makeGuestModel()
        let m = hostMatch()
        let text = try XCTUnwrap(CrossPlayModel.jsonText(m))
        model.handle(from: 1, .start(game: "ridgeshot", match: text))
        XCTAssertEqual(started()?.id, m.id)
        XCTAssertEqual(model.mySlot, .two)
        XCTAssertEqual(model.localPlayerId, "tether.two")

        let (shot, script) = try shoot(m)               // slot one (the host) fires first
        model.handle(from: 1, .shot(script: script, shot: try XCTUnwrap(CrossPlayModel.jsonText(shot))))
        XCTAssertNil(model.notice)
        let after = try XCTUnwrap(updated().last)
        XCTAssertEqual(after.shotsByPlayer[.one]?.first, shot)
        XCTAssertEqual(after.currentShooter, .two)
    }

    func testTamperedShotIsRejected() throws {
        let (model, _, updated) = makeGuestModel()
        let m = hostMatch()
        model.handle(from: 1, .start(game: "ridgeshot", match: try XCTUnwrap(CrossPlayModel.jsonText(m))))
        let (shot, script) = try shoot(m)
        // Claim a perfect score the script does not produce.
        let forged = Shot(id: shot.id, endIndex: shot.endIndex, shotIndex: shot.shotIndex, station: shot.station,
                          chosenHoldoverYards: shot.chosenHoldoverYards, aimOffset: shot.aimOffset,
                          hitPoint: HitPoint(xMeters: 0, yMeters: 0), score: 10, holdSeconds: shot.holdSeconds)
        XCTAssertNotEqual(forged, shot)
        model.handle(from: 1, .shot(script: script, shot: try XCTUnwrap(CrossPlayModel.jsonText(forged))))
        XCTAssertEqual(model.notice, .shotRejected)
        XCTAssertTrue(updated().isEmpty)
    }

    func testScriptlessAndOutOfTurnShotsAreIgnored() throws {
        let (model, _, updated) = makeGuestModel()
        let m = hostMatch()
        model.handle(from: 1, .start(game: "ridgeshot", match: try XCTUnwrap(CrossPlayModel.jsonText(m))))
        let (shot, script) = try shoot(m)
        let text = try XCTUnwrap(CrossPlayModel.jsonText(shot))
        model.handle(from: 1, .shot(script: [], shot: text))          // no script: cannot be verified
        XCTAssertEqual(model.notice, .shotRejected)
        XCTAssertTrue(updated().isEmpty)
        model.handle(from: 1, .shot(script: script, shot: text))      // accepted once…
        XCTAssertEqual(updated().count, 1)
        model.handle(from: 1, .shot(script: script, shot: text))      // …then it is the guest's turn: replay ignored
        XCTAssertEqual(updated().count, 1)
    }

    func testRejectsAnotherGamesLobbyAndAnimalMatchWithoutVerification() throws {
        let (model, started, _) = makeGuestModel()
        model.handle(from: 1, .start(game: "pinline", match: "{}"))
        XCTAssertEqual(model.notice, .wrongGame)
        XCTAssertNil(started())

        let lobby = Lobby(baseURL: URL(string: "https://example.invalid")!, displayName: "G")
        let unverified = CrossPlayModel(displayName: "G", localPlayer: .localGuest, format: .quickfire,
                                        targetMode: .olympic, isAdultVerified: { false }, lobby: lobby)
        var began = false
        unverified.onMatchStarted = { _ in began = true }
        var animals = hostMatch()
        animals = Match(format: .quickfire, player1: animals.player1, player2: animals.player2, targetMode: .animalsOnly, rangeSeed: 1)
        unverified.handle(from: 1, .start(game: "ridgeshot", match: try XCTUnwrap(CrossPlayModel.jsonText(animals))))
        XCTAssertEqual(unverified.notice, .needsAgeVerification)
        XCTAssertFalse(began)
    }

    func testInviteLinkPointsAtTheShooterPage() {
        XCTAssertEqual(Lobby.inviteURL(base: CrossPlayModel.defaultRelay, code: "ABCDE", path: "/shooter/")?.absoluteString,
                       "https://tether-relay.wemiller.workers.dev/shooter/?c=ABCDE")
    }
}
