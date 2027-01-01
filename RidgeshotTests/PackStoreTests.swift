import XCTest
import MillerSuite
import RidgeshotCore
@testable import Ridgeshot

private final class MemoryClaim: FreeClaimStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    init(_ value: String? = nil) { self.value = value }
    func read() -> String? { lock.withLock { value } }
    func write(_ slug: String) { lock.withLock { value = slug } }
}

private struct FakeSource: PackStoreSource {
    var original: String?
    var owned: Set<String> = []
    var buyResult = true
    func originalAppVersion() async -> String? { original }
    func ownedProductIDs() async -> Set<String> { owned }
    func offers(for ids: [String]) async -> [PackOffer] {
        ids.map { PackOffer(id: $0, displayName: $0, displayPrice: "$1.99") }
    }
    func purchase(_ productID: String) async throws -> Bool { buyResult }
    func sync() async {}
}

private struct ActiveBundle: PackEntitlementSource { var isActive: Bool { true } }

/// Snapshot/restore keys in the shared defaults the gear code reads.
private final class SharedKeysSnapshot {
    private let keys: [String]
    private var saved: [String: Any] = [:]
    init(_ keys: [String]) {
        self.keys = keys
        for k in keys {
            if let v = SharedDefaults.resolved.object(forKey: k) { saved[k] = v }
            SharedDefaults.resolved.removeObject(forKey: k)
        }
    }
    func restore() {
        for k in keys {
            if let v = saved[k] { SharedDefaults.resolved.set(v, forKey: k) } else { SharedDefaults.resolved.removeObject(forKey: k) }
        }
    }
}

@MainActor
final class PackStoreTests: XCTestCase {
    private var scratch: ScratchDefaults!
    private var claim: MemoryClaim!

    override func setUp() async throws {
        scratch = ScratchDefaults()
        claim = MemoryClaim()
    }
    override func tearDown() async throws { scratch.tearDown() }

    private func make(_ source: FakeSource, bundles: [any PackEntitlementSource] = [NoBundleEntitlement()]) -> PackStore {
        PackStore(source: source, ledger: FreeClaimLedger(stores: [claim]),
                  cache: PackUnlockCache(defaults: scratch.defaults), bundles: bundles)
    }

    /// Who is never offered the plans. A bought pack is read from the App Store itself when the offer is due.
    func testBuyersAreNeverOfferedThePlans() async {
        let fresh = make(FakeSource(original: String(PackAccess.firstPaidBuild)))
        await fresh.refresh()
        XCTAssertFalse(fresh.hasPaid)
        let earlier = make(FakeSource(original: "5"))
        await earlier.refresh()
        XCTAssertTrue(earlier.hasPaid, "bought the game while it had a price")
        XCTAssertTrue(make(FakeSource(), bundles: [ActiveBundle()]).hasPaid)
    }

    func testNewInstallStartsLockedEvenForAnOldBuyer() async {
        let fresh = make(FakeSource(original: String(PackAccess.firstPaidBuild)))
        await fresh.refresh()
        XCTAssertEqual(fresh.unlocked, [])
        XCTAssertFalse(fresh.isLegacyBuyer)
        let payer = make(FakeSource(original: "5"))
        await payer.refresh()
        XCTAssertTrue(payer.isLegacyBuyer)
        XCTAssertEqual(payer.unlocked, [], "every new pack costs money for everyone")
    }

    func testPurchasedPackUnlocksOnlyThatPack() async {
        let store = make(FakeSource(original: "99", owned: [PackID.ladder.productID, "com.other.thing"]))
        await store.refresh()
        XCTAssertEqual(store.unlocked, [.ladder])
        XCTAssertFalse(store.isUnlocked(.steelrun))
    }

    func testBuyUnlocksAndCachesForOffline() async {
        let store = make(FakeSource(original: "99", owned: [PackID.tracers.productID]))
        await store.buy(.tracers)
        XCTAssertTrue(store.isUnlocked(.tracers))
        XCTAssertTrue(make(FakeSource(original: nil)).isUnlocked(.tracers), "a fresh store starts from the cached answer")
        XCTAssertEqual(PackUnlockCache(defaults: scratch.defaults).unlocked, [.tracers])
    }

    func testFailedBuyStaysLockedAndRefundRelocks() async {
        let failed = make(FakeSource(original: "99", buyResult: false))
        await failed.buy(.ladder)
        XCTAssertEqual(failed.unlocked, [])
        let bought = make(FakeSource(original: "99", owned: [PackID.ladder.productID]))
        await bought.refresh()
        XCTAssertTrue(bought.isUnlocked(.ladder))
        let refunded = make(FakeSource(original: "99"))
        await refunded.refresh()
        XCTAssertEqual(refunded.unlocked, [])
    }

    func testRestoreWithNothingShowsMessage() async {
        let store = make(FakeSource(original: "99"))
        await store.restore()
        XCTAssertNotNil(store.message)
    }

    func testFreePickIsOneTimeAndSurvivesReinstall() async {
        let store = make(FakeSource(original: "99"))
        XCTAssertTrue(store.canClaimFree)
        XCTAssertTrue(store.claimFree(.nightfall))
        XCTAssertTrue(store.isUnlocked(.nightfall))
        XCTAssertFalse(store.claimFree(.ladder), "never changed after")
        XCTAssertFalse(store.isUnlocked(.ladder))
        let reinstalled = PackStore(source: FakeSource(original: "99"), ledger: FreeClaimLedger(stores: [claim]),
                                    cache: PackUnlockCache(defaults: ScratchDefaults().defaults))
        XCTAssertTrue(reinstalled.isUnlocked(.nightfall))
        XCTAssertFalse(reinstalled.canClaimFree)
    }

    func testFreePickCannotBeWastedOnAnOwnedPack() async {
        let store = make(FakeSource(original: "99", owned: [PackID.ladder.productID]))
        await store.refresh()
        XCTAssertFalse(store.claimFree(.ladder))
        XCTAssertTrue(store.canClaimFree)
    }

    func testPlayerWonUnlocksEverythingWhileActiveAndLapseDropsIt() async {
        let sub = make(FakeSource(original: "99", owned: [PackID.tracers.productID]), bundles: [ActiveBundle()])
        await sub.refresh()
        XCTAssertEqual(sub.unlocked, Set(PackID.allCases))
        XCTAssertTrue(sub.bundleActive)
        XCTAssertEqual(PackUnlockCache(defaults: scratch.defaults).owned, [.tracers])
        let relaunch = make(FakeSource(original: nil))
        XCTAssertEqual(relaunch.unlocked, [.tracers], "a relaunch with no bundle answer keeps only what was bought")
        await relaunch.refresh()
        XCTAssertEqual(relaunch.unlocked, [], "the refresh drops what only the lapsed bundle unlocked (nothing is owned in the source)")
    }

    func testSellsTheGameTiers() {
        let ids = PlayerWonEntitlement.sellableProductIDs
        XCTAssertEqual(ids.count, 5, "two tiers times two periods, plus the Ultimate lifetime")
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("com.blainemiller.ridgeshot.suite.") })
        XCTAssertTrue(ids.contains("com.blainemiller.ridgeshot.suite.playerwon.monthly"))
        XCTAssertFalse(ids.contains { $0.contains(".suite.suite.") })
    }

    func testPlayerWonWithoutVerifierNeverUnlocks() async {
        let bridge = PlayerWonEntitlement(coverage: nil, defaults: scratch.defaults)
        XCTAssertFalse(bridge.isActive)
        let refreshed = await bridge.refresh()
        XCTAssertFalse(refreshed)
    }

    /// A Release bridge whose only purchase was made in `purchase`, installed from `install`.
    private func bridge(purchase: SuiteEnvironment?, install: SuiteEnvironment?) -> PlayerWonEntitlement {
        PlayerWonEntitlement(coverage: { accepted in purchase.map { accepted.contains($0) } ?? false },
                             install: { install }, isDebug: false, defaults: scratch.defaults)
    }

    func testAnAppStoreInstallCountsStorePurchasesOnly() async {
        let paid = await bridge(purchase: .production, install: .production).refresh()
        XCTAssertTrue(paid)
        let sandbox = bridge(purchase: .sandbox, install: .production)
        XCTAssertTrue(sandbox.isActive, "starts from the last answer")
        let covered = await sandbox.refresh()
        XCTAssertFalse(covered)
        XCTAssertFalse(sandbox.isActive)
    }

    func testBetaAndReviewInstallsUnlockWithTheirOwnPurchases() async {
        for purchase in [SuiteEnvironment.sandbox, .production] {
            let covered = await bridge(purchase: purchase, install: .sandbox).refresh()
            XCTAssertTrue(covered, "\(purchase)")
        }
    }

    func testAnUnreadableInstallKeepsWhatIsUnlockedAndAddsOnlyStorePurchases() async {
        let new = await bridge(purchase: .sandbox, install: nil).refresh()
        XCTAssertFalse(new, "nothing new unlocks from the sandbox")
        let paid = await bridge(purchase: .production, install: nil).refresh()
        XCTAssertTrue(paid)
        let kept = await bridge(purchase: .sandbox, install: nil).refresh()
        XCTAssertTrue(kept, "already unlocked, and its purchase still counts")
        let lapsed = await bridge(purchase: nil, install: nil).refresh()
        XCTAssertFalse(lapsed, "a purchase that ended ends here too")
    }
}

final class RangeSelectionTests: AgeGateIsolatedTestCase {
    nonisolated(unsafe) private var snapshot: SharedKeysSnapshot!
    nonisolated(unsafe) private var packDefaults: ScratchDefaults!
    nonisolated(unsafe) private var savedRange: Any?
    nonisolated private static let rangeKey = "ridgeshot.preferredRange"

    override func setUp() {
        super.setUp()
        snapshot = SharedKeysSnapshot([PackUnlockCache.key, PackUnlockCache.ownedKey, "bulletTrailColor", RifleFinish.key])
        savedRange = UserDefaults.standard.object(forKey: Self.rangeKey)
        UserDefaults.standard.removeObject(forKey: Self.rangeKey)
        packDefaults = ScratchDefaults()
    }
    override func tearDown() {
        snapshot.restore()
        if let savedRange { UserDefaults.standard.set(savedRange, forKey: Self.rangeKey) } else { UserDefaults.standard.removeObject(forKey: Self.rangeKey) }
        packDefaults.tearDown()
        super.tearDown()
    }

    @MainActor private func session(adult: Bool, unlocked: Set<PackID>) -> GameSession {
        AgeGateStore.saveStatus(adult ? .adultVerified : .notAdult)
        let s = GameSession(ageGate: AgeGateService(requester: MockAgeRangeRequester()),
                            soloBests: SoloPersonalBests(defaults: packDefaults.defaults, keyPrefix: "test.solo"))
        let cache = PackUnlockCache(defaults: packDefaults.defaults)
        cache.owned = unlocked
        cache.unlocked = unlocked
        s.packStore = PackStore(source: FakeSource(original: "99"), ledger: FreeClaimLedger(stores: [MemoryClaim()]), cache: cache)
        return s
    }

    @MainActor private func routed(_ s: GameSession) -> Match? { if case .game(let m) = s.route { return m }; return nil }

    @MainActor func testLockedRangeIsNeverUsedButTheChoiceIsKept() {
        let s = session(adult: true, unlocked: [])
        s.preferredRange = .ladder
        XCTAssertNil(s.effectiveRange)
        XCTAssertEqual(s.preferredRange, .ladder)
        s.startSoloMatch(format: .quickfire)
        XCTAssertNil(routed(s)?.rangePack)
    }

    @MainActor func testUnlockedRangeSeedsTheMatch() {
        let s = session(adult: true, unlocked: [.ladder])
        s.preferredRange = .ladder
        s.startSoloMatch(format: .quickfire)
        XCTAssertEqual(routed(s)?.rangePack, "ladder")
        s.startLocalMatch(format: .quickfire)
        XCTAssertEqual(routed(s)?.rangePack, "ladder")
    }

    @MainActor func testIncomingRangeMatchPlaysWithoutOwningThePack() {
        let s = session(adult: true, unlocked: [])
        s.enterIMessageMatch(Match(format: .quickfire, player1: .localGuest, player2: .localChallenger, rangePack: "crosswind"))
        XCTAssertEqual(routed(s)?.rangePack, "crosswind", "a joiner must never be gated")
    }

    @MainActor func testRematchKeepsTheRangeOnlyForAnOwner() {
        let m = Match(format: .quickfire, player1: .localGuest, player2: .localChallenger, rangePack: "ladder")
        XCTAssertEqual(session(adult: true, unlocked: [.ladder]).rangeForNewMatch(from: m), "ladder")
        XCTAssertNil(session(adult: true, unlocked: []).rangeForNewMatch(from: m))
    }

    @MainActor func testRangeSoloRoundKeepsALocalBestAndSkipsTheBoards() {
        let s = session(adult: true, unlocked: [.ladder])
        var m = Match(format: .quickfire, player1: .localGuest, player2: .soloGhost, rangePack: "ladder")
        m.outcome = .player1Won
        let key = "ridgeshot.rangeBest.ladder.quickfire.olympic"
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        s.finishMatch(m)
        XCTAssertNotNil(s.lastSoloResult)
        XCTAssertNotNil(GameSession.rangeBests(for: "ladder").best(format: .quickfire, targetMode: .olympic))
        XCTAssertEqual(s.route, .results(m))
    }

    @MainActor func testLockedTracerFallsBackToAmberWithoutLosingTheChoice() {
        SharedDefaults.resolved.set("teal", forKey: "bulletTrailColor")
        XCTAssertEqual(BulletTrailColor.current(), .amber)
        XCTAssertEqual(SharedDefaults.resolved.string(forKey: "bulletTrailColor"), "teal")
        PackUnlockCache(defaults: SharedDefaults.resolved).unlocked = [.tracers]
        XCTAssertEqual(BulletTrailColor.current(), .teal)
        PackUnlockCache(defaults: SharedDefaults.resolved).unlocked = [.ladder]
        XCTAssertEqual(BulletTrailColor.current(), .amber, "only the Tracers pack unlocks tracers")
    }

    @MainActor func testOpponentNeverReceivesPaidTracers() {
        SharedDefaults.resolved.set("amber", forKey: "bulletTrailColor")
        for _ in 0..<300 {
            var p1 = Player.localGuest
            var p2 = Player(id: "x", displayName: "x")
            BulletTrailColor.stampDistinctColors(p1: &p1, p2: &p2)
            XCTAssertFalse(GearCatalog.isPaid(tracer: p2.trailColorRaw))
        }
        XCTAssertEqual(Set(BulletTrailColor.freeCases.map(\.rawValue)), Set(GearCatalog.freeTracers))
    }

    @MainActor func testStockFinishAppliesOnlyWhenOwned() {
        SharedDefaults.resolved.set("gold", forKey: RifleFinish.key)
        var p = Player.localGuest
        let standard = p.rifleColorHex
        RifleFinish.stamp(&p)
        XCTAssertEqual(p.rifleColorHex, standard, "locked finish: the slot colour as before")
        PackUnlockCache(defaults: SharedDefaults.resolved).unlocked = [.stocks]
        RifleFinish.stamp(&p)
        XCTAssertEqual(p.rifleColorHex, "C9A227")
    }
}
