import XCTest
import RidgeshotCore
@testable import Ridgeshot

/// App Group pending-turn hand-off and the delete-and-replay anti-cheat.
final class IMessageMatchBridgeTests: XCTestCase {

    private var scratch: ScratchDefaults!

    override func setUp() {
        super.setUp()
        scratch = ScratchDefaults()
        IMessageMatchBridge.defaultsOverride = scratch.defaults
    }

    override func tearDown() {
        IMessageMatchBridge.defaultsOverride = nil
        scratch.tearDown()
        super.tearDown()
    }

    /// Advance `match` by `n` recorded shots (alternating, low scores).
    private func advanced(_ match: Match, by n: Int) -> Match {
        (0..<n).reduce(match) { m, _ in
            MatchEngine.recordShot(Fixtures.shot(score: 1, end: m.endIndex, index: m.shotIndex), in: m)
        }
    }

    // MARK: - Pending turn

    func testPendingTurnSaveLoadClear() {
        XCTAssertNil(IMessageMatchBridge.loadPendingTurn())
        let m = advanced(Fixtures.match(format: .classic, originator: "orig"), by: 3)
        IMessageMatchBridge.savePendingTurn(m)
        XCTAssertEqual(IMessageMatchBridge.loadPendingTurn(), m)
        IMessageMatchBridge.clearPendingTurn()
        XCTAssertNil(IMessageMatchBridge.loadPendingTurn())
    }

    func testSavingAgainReplacesThePendingTurn() {
        let a = Fixtures.match(format: .quickfire)
        let b = Fixtures.match(format: .tournament)
        IMessageMatchBridge.savePendingTurn(a)
        IMessageMatchBridge.savePendingTurn(b)
        XCTAssertEqual(IMessageMatchBridge.loadPendingTurn()?.id, b.id)
    }

    func testCorruptPendingDataLoadsAsNil() {
        scratch.defaults.set(Data("garbage".utf8), forKey: "ridgeshot.pendingOutgoingTurn")
        XCTAssertNil(IMessageMatchBridge.loadPendingTurn())
    }

    // MARK: - totalShots

    func testTotalShotsCountsBothPlayers() {
        let base = Fixtures.match()
        XCTAssertEqual(IMessageMatchBridge.totalShots(in: base), 0)
        XCTAssertEqual(IMessageMatchBridge.totalShots(in: advanced(base, by: 5)), 5)
        XCTAssertEqual(IMessageMatchBridge.totalShots(in: Fixtures.match(shotsPerPlayer: 4)), 8)
    }

    // MARK: - Anti-tamper

    func testForwardStepIsAccepted() {
        let start = Fixtures.match()
        let s2 = advanced(start, by: 2)
        IMessageMatchBridge.recordMatchProgress(s2)
        let s3 = advanced(s2, by: 1)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(s3), s3)
    }

    func testEqualProgressIsAccepted() {
        let s4 = advanced(Fixtures.match(), by: 4)
        IMessageMatchBridge.recordMatchProgress(s4)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(s4), s4)
    }

    func testRegressedBubbleSnapsToCachedNewerSnapshot() {
        // The delete-and-replay cheat: progress was 5, the sender deleted
        // the newest bubble and re-opens the 3-shot one hoping to re-shoot.
        let s3 = advanced(Fixtures.match(), by: 3)
        let s5 = advanced(s3, by: 2)
        IMessageMatchBridge.recordMatchProgress(s3)
        IMessageMatchBridge.recordMatchProgress(s5)
        let resolved = IMessageMatchBridge.resolveIncomingMatch(s3)
        XCTAssertEqual(resolved, s5)
        XCTAssertEqual(IMessageMatchBridge.totalShots(in: resolved), 5)
    }

    func testRecordKeepsOnlyTheHighestProgress() {
        let s2 = advanced(Fixtures.match(), by: 2)
        let s6 = advanced(s2, by: 4)
        IMessageMatchBridge.recordMatchProgress(s6)
        IMessageMatchBridge.recordMatchProgress(s2)   // late, stale write
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(s2), s6,
                       "a stale record must not lower the stored high-water mark")
    }

    func testProgressIsIsolatedPerMatchId() {
        let a5 = advanced(Fixtures.match(), by: 5)
        IMessageMatchBridge.recordMatchProgress(a5)
        let otherMatchAt1 = advanced(Fixtures.match(), by: 1)
        XCTAssertNotEqual(otherMatchAt1.id, a5.id)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(otherMatchAt1), otherMatchAt1)
    }

    func testUnknownMatchIsAcceptedAsIs() {
        let fresh = advanced(Fixtures.match(), by: 3)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(fresh), fresh)
    }

    // MARK: - Deterministic rematch id

    func testRematchIdIsStable() {
        let prior = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
        XCTAssertEqual(UUID.deterministicRematchID(from: prior), UUID.deterministicRematchID(from: prior))
    }

    func testRematchIdPinnedValueNeverDrifts() {
        // Both players' devices (possibly on different builds) must compute
        // the same id. Pin one value so an algorithm change can't slip in.
        let prior = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
        let first = UUID.deterministicRematchID(from: prior)
        let again = (0..<20).map { _ in UUID.deterministicRematchID(from: prior) }
        XCTAssertTrue(again.allSatisfy { $0 == first })
        XCTAssertEqual(first.uuidString, Self.pinnedRematchID)
    }
    private static let pinnedRematchID = "A494D8D8-9EF0-4ED6-884D-6AE3F49D1687"

    func testRematchIdHasRFC4122Version4AndVariantBits() {
        for _ in 0..<200 {
            let id = UUID.deterministicRematchID(from: UUID())
            let bytes = withUnsafeBytes(of: id.uuid) { Array($0) }
            XCTAssertEqual(bytes[6] & 0xF0, 0x40, "version nibble")
            XCTAssertEqual(bytes[8] & 0xC0, 0x80, "variant bits")
        }
    }

    func testRematchIdsDifferPerPriorAndNeverEqualThePrior() {
        var seen = Set<UUID>()
        for _ in 0..<500 {
            let prior = UUID()
            let next = UUID.deterministicRematchID(from: prior)
            XCTAssertNotEqual(next, prior)
            seen.insert(next)
        }
        XCTAssertEqual(seen.count, 500, "rematch ids collided across distinct priors")
    }

    func testRematchChainProducesFreshIdsEachRound() {
        var id = UUID()
        var chain: [UUID] = [id]
        for _ in 0..<10 {
            id = UUID.deterministicRematchID(from: id)
            chain.append(id)
        }
        XCTAssertEqual(Set(chain).count, chain.count)
    }
}
