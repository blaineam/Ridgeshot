import XCTest
import RidgeshotCore
@testable import Ridgeshot

/// GameSession routing + age-gate enforcement on every entry point, solo
/// personal bests, and the ridgeshot://match deep link.
@MainActor
final class GameSessionRoutingTests: AgeGateIsolatedTestCase {

    nonisolated(unsafe) private var bests: ScratchDefaults!
    nonisolated(unsafe) private var mock: MockAgeRangeRequester!
    /// GameSession persists `preferredTargetMode` straight to
    /// UserDefaults.standard — i.e. the test HOST app's real preference.
    /// Snapshot and restore it so a test that sets `.animalsOnly` can't leak
    /// into later tests or the simulator's installed app.
    nonisolated(unsafe) private var savedTargetMode: Any?
    nonisolated private static let targetModeKey = "ridgeshot.preferredTargetMode"

    override func setUp() {
        super.setUp()
        savedTargetMode = UserDefaults.standard.object(forKey: Self.targetModeKey)
        UserDefaults.standard.removeObject(forKey: Self.targetModeKey)
        bests = ScratchDefaults()
        mock = MockAgeRangeRequester(outcome: .verifiedAdult)
    }

    override func tearDown() {
        bests.tearDown()
        if let savedTargetMode {
            UserDefaults.standard.set(savedTargetMode, forKey: Self.targetModeKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.targetModeKey)
        }
        super.tearDown()
    }

    private func session(adult: Bool) -> GameSession {
        AgeGateStore.saveStatus(adult ? .adultVerified : .notAdult)
        return GameSession(
            ageGate: AgeGateService(requester: mock),
            soloBests: SoloPersonalBests(defaults: bests.defaults, keyPrefix: "test.solo")
        )
    }

    private func routedMatch(_ s: GameSession) -> Match? {
        if case .game(let m) = s.route { return m }
        return nil
    }

    // MARK: - iMessage entry

    func testAnimalMatchIsBlockedForNonAdultAndRouteUnchanged() {
        let s = session(adult: false)
        let animal = Fixtures.match(targetMode: .animalsOnly)
        s.enterIMessageMatch(animal)
        XCTAssertEqual(s.route, .menu)
        XCTAssertEqual(s.blockedAnimalMatch?.match, animal)
        XCTAssertEqual(s.blockedAnimalMatch?.origin, .iMessage)
    }

    func testInanimateMatchRoutesToGameWithIMessageOrigin() {
        let s = session(adult: false)
        for mode in [TargetMode.olympic, .steelOnly, .bottleBlast] {
            let m = Fixtures.match(targetMode: mode)
            s.enterIMessageMatch(m)
            XCTAssertEqual(routedMatch(s), m, "\(mode)")
            XCTAssertEqual(s.matchOrigin, .iMessage)
            XCTAssertNil(s.blockedAnimalMatch)
        }
    }

    func testAdultEntersAnimalMatchDirectly() {
        let s = session(adult: true)
        let animal = Fixtures.match(targetMode: .animalsOnly)
        s.enterIMessageMatch(animal)
        XCTAssertEqual(routedMatch(s), animal)
        XCTAssertNil(s.blockedAnimalMatch)
    }

    /// The alert's "Verify Age" button dismisses the alert, whose binding
    /// clears `blockedAnimalMatch` before verification finishes. The match
    /// captured at tap time must still re-enter (it used to be dropped).
    func testRetryWithCapturedMatchAfterAlertDismissalReenters() async {
        let s = session(adult: false)
        let animal = Fixtures.match(targetMode: .animalsOnly)
        s.enterIMessageMatch(animal)
        let captured = s.blockedAnimalMatch
        XCTAssertNotNil(captured)
        s.blockedAnimalMatch = nil   // alert dismissed

        AgeGateStore.saveStatus(.undetermined)
        mock.outcome = .verifiedAdult
        let verified = await s.ageGate.requestAdultVerification()
        XCTAssertTrue(verified)
        s.retryBlockedAnimalMatch(captured)
        XCTAssertEqual(routedMatch(s), animal)
        XCTAssertEqual(s.matchOrigin, .iMessage)
        XCTAssertNil(s.blockedAnimalMatch)
    }

    func testRetryBlockedMatchAfterVerificationReentersThroughIMessage() async {
        let s = session(adult: false)
        let animal = Fixtures.match(targetMode: .animalsOnly)
        s.enterIMessageMatch(animal)
        XCTAssertNotNil(s.blockedAnimalMatch)

        // Not yet verified: retry is a no-op.
        s.retryBlockedAnimalMatch()
        XCTAssertEqual(s.route, .menu)
        XCTAssertNotNil(s.blockedAnimalMatch)

        // The adult clears verification from the alert, then retries.
        AgeGateStore.saveStatus(.undetermined)
        mock.outcome = .verifiedAdult
        let verified = await s.ageGate.requestAdultVerification()
        XCTAssertTrue(verified)
        s.retryBlockedAnimalMatch()
        XCTAssertEqual(routedMatch(s), animal)
        XCTAssertEqual(s.matchOrigin, .iMessage)
        XCTAssertNil(s.blockedAnimalMatch)
    }

    // MARK: - New matches

    func testRematchCoercesAnimalsToOlympicForMinor() {
        let s = session(adult: false)
        let prior = Fixtures.match(format: .tournament, targetMode: .animalsOnly)
        s.rematch(from: prior)
        let m = try? XCTUnwrap(routedMatch(s))
        XCTAssertEqual(m?.targetMode, .olympic)
        XCTAssertEqual(m?.format, .tournament)
        XCTAssertNotEqual(m?.id, prior.id)
        XCTAssertEqual(m?.player1, prior.player1)
        XCTAssertEqual(m?.player2, prior.player2)
        XCTAssertEqual(m.map { IMessageMatchBridge.totalShots(in: $0) }, 0)
        XCTAssertEqual(s.matchOrigin, .local)
    }

    func testRematchKeepsAnimalsForAdult() {
        let s = session(adult: true)
        s.rematch(from: Fixtures.match(targetMode: .animalsOnly))
        XCTAssertEqual(routedMatch(s)?.targetMode, .animalsOnly)
    }

    func testStartLocalMatchSeedsPassAndPlayWithDistinctColours() {
        let s = session(adult: true)
        s.startLocalMatch(format: .quickfire)
        let m = try? XCTUnwrap(routedMatch(s))
        XCTAssertEqual(m?.format, .quickfire)
        XCTAssertEqual(m?.player2.id, Player.localChallenger.id)
        XCTAssertNotEqual(m?.player1.trailColorRaw, m?.player2.trailColorRaw)
        XCTAssertEqual(m?.outcome, .inProgress)
        XCTAssertEqual(s.matchOrigin, .local)
    }

    func testStartSoloMatchUsesGhostSlot() {
        let s = session(adult: true)
        s.startSoloMatch(format: .classic)
        let m = routedMatch(s)
        XCTAssertEqual(m?.isSolo, true)
        XCTAssertEqual(m?.player2.id, Player.soloGhost.id)
    }

    func testNewMatchesUseSanitisedPreference() {
        let s = session(adult: false)
        s.preferredTargetMode = .animalsOnly    // stale preference
        XCTAssertEqual(s.effectiveTargetMode, .olympic)
        s.startLocalMatch(format: .classic)
        XCTAssertEqual(routedMatch(s)?.targetMode, .olympic)
        s.startSoloMatch(format: .classic)
        XCTAssertEqual(routedMatch(s)?.targetMode, .olympic)
    }

    // MARK: - finishMatch

    private func completedSolo(score perShot: Int) -> Match {
        var m = Match(format: .quickfire, player1: .localGuest, player2: .soloGhost,
                      targetMode: .steelOnly, rangeSeed: 3)
        while !m.isComplete {
            m = MatchEngine.recordShot(Fixtures.shot(score: perShot, end: m.endIndex, index: m.shotIndex), in: m)
        }
        return m
    }

    func testFinishSoloRecordsPersonalBest() {
        let s = session(adult: true)
        s.finishMatch(completedSolo(score: 8))
        XCTAssertEqual(s.lastSoloResult, .init(score: 72, best: 72, isNewBest: true))
        if case .results = s.route {} else { XCTFail("solo finish must route to results") }

        s.finishMatch(completedSolo(score: 5))
        XCTAssertEqual(s.lastSoloResult, .init(score: 45, best: 72, isNewBest: false))

        s.finishMatch(completedSolo(score: 9))
        XCTAssertEqual(s.lastSoloResult, .init(score: 81, best: 81, isNewBest: true))
        XCTAssertEqual(SoloPersonalBests(defaults: bests.defaults, keyPrefix: "test.solo")
                        .best(format: .quickfire, targetMode: .steelOnly), 81)
    }

    func testFinishDuelClearsSoloResult() {
        let s = session(adult: true)
        s.finishMatch(completedSolo(score: 8))
        XCTAssertNotNil(s.lastSoloResult)
        var duel = Fixtures.match(shotsPerPlayer: 30)
        duel.outcome = .player1Won
        s.finishMatch(duel)
        XCTAssertNil(s.lastSoloResult)
        XCTAssertEqual(s.route, .results(duel))
    }

    // MARK: - Scene phase

    func testBackgroundTurnEventIsDeferredUntilActive() {
        let s = session(adult: true)
        s.startLocalMatch(format: .classic)
        XCTAssertNotNil(routedMatch(s))

        s.setScenePhaseActive(false)
        s.turnEventGate.submit(.matchRemoved)
        XCTAssertEqual(s.pendingTurnEventCount, 1)
        XCTAssertNotNil(routedMatch(s), "nothing may be handled while backgrounded")

        s.setScenePhaseActive(true)
        XCTAssertEqual(s.pendingTurnEventCount, 0)
        XCTAssertEqual(s.route, .menu, "deferred matchRemoved handled on activation")
    }

    func testActiveTurnEventIsHandledImmediately() {
        let s = session(adult: true)
        s.startLocalMatch(format: .classic)
        s.setScenePhaseActive(true)
        s.turnEventGate.submit(.matchRemoved)
        XCTAssertEqual(s.pendingTurnEventCount, 0)
        XCTAssertEqual(s.route, .menu)
    }

    // MARK: - Deep link

    private func link(_ payload: String, scheme: String = "ridgeshot", host: String = "match") -> URL {
        var c = URLComponents()
        c.scheme = scheme
        c.host = host
        c.queryItems = [URLQueryItem(name: "payload", value: payload)]
        return c.url!
    }

    func testValidDeepLinkRoutesToIMessageGame() {
        let s = session(adult: false)
        let m = Fixtures.match(shotsPerPlayer: 12)
        XCTAssertTrue(s.handleDeepLink(link(MatchPayloadCodec.encode(m))))
        XCTAssertEqual(routedMatch(s), m)
        XCTAssertEqual(s.matchOrigin, .iMessage)
    }

    func testLegacyPayloadDeepLinkRoutes() throws {
        let s = session(adult: false)
        let m = Fixtures.match(shotsPerPlayer: 1)
        let legacy = try JSONEncoder().encode(m).base64EncodedString()
        XCTAssertTrue(s.handleDeepLink(link(legacy)))
        XCTAssertEqual(routedMatch(s), m)
    }

    func testDeepLinkAnimalMatchIsGatedForMinor() {
        let s = session(adult: false)
        let m = Fixtures.match(targetMode: .animalsOnly)
        s.handleDeepLink(link(MatchPayloadCodec.encode(m)))
        XCTAssertEqual(s.route, .menu)
        XCTAssertEqual(s.blockedAnimalMatch?.match.id, m.id)
    }

    func testWrongSchemeHostOrPayloadIsIgnored() {
        let s = session(adult: true)
        let good = MatchPayloadCodec.encode(Fixtures.match())
        XCTAssertFalse(s.handleDeepLink(link(good, scheme: "https")))
        XCTAssertFalse(s.handleDeepLink(link(good, host: "lobby")))
        XCTAssertFalse(s.handleDeepLink(link("z.garbage")))
        XCTAssertFalse(s.handleDeepLink(URL(string: "ridgeshot://match")!))
        XCTAssertEqual(s.route, .menu)
        XCTAssertNil(s.blockedAnimalMatch)
    }
}
