//
//  PackTests.swift
//  RidgeshotCoreTests
//
//  Optional one-time packs: catalog, access rules, the free pick, curated
//  ranges, gear fallbacks and the content / leaderboard rules that keep a
//  paid range from becoming an edge. Pure logic, no StoreKit.
//

import XCTest
@testable import RidgeshotCore

final class PackCatalogTests: XCTestCase {
    func testProductIDsRoundTripAndAreUnique() {
        let ids = PackID.allCases.map(\.productID)
        XCTAssertEqual(Set(ids).count, PackID.allCases.count)
        for pack in PackID.allCases {
            XCTAssertEqual(PackID(productID: pack.productID), pack)
            XCTAssertTrue(pack.productID.hasPrefix("com.blainemiller.ridgeshot.pack."))
        }
        XCTAssertNil(PackID(productID: "com.blainemiller.ridgeshot.pack.nope"))
        XCTAssertNil(PackID(productID: "com.blainemiller.ridgeshot.suite.playerwon.monthly"))
    }

    func testKindsAndCounts() {
        XCTAssertEqual(Set(PackID.gearPacks), [.stocks, .tracers])
        XCTAssertEqual(Set(PackID.rangePacks), [.ladder, .crosswind, .steelrun, .nightfall])
        XCTAssertEqual(PackID.gearPacks.count + PackID.rangePacks.count, PackID.allCases.count)
    }
}

final class PackAccessTests: XCTestCase {
    func testGrandfathering() {
        let first = PackAccess.firstPaidBuild
        XCTAssertTrue(PackAccess.isGrandfathered(originalAppVersion: "1"))
        XCTAssertTrue(PackAccess.isGrandfathered(originalAppVersion: String(first - 1)))
        XCTAssertFalse(PackAccess.isGrandfathered(originalAppVersion: String(first)))
        XCTAssertFalse(PackAccess.isGrandfathered(originalAppVersion: nil))
        XCTAssertFalse(PackAccess.isGrandfathered(originalAppVersion: "1.0"), "an unparsable version must never count")
        XCTAssertFalse(PackAccess.isGrandfathered(originalAppVersion: ""))
        XCTAssertTrue(PackAccess.isGrandfathered(originalAppVersion: " 12 "))
    }

    func testNewPacksCostMoneyForEveryone() {
        // Grandfathering never unlocks a pack: nothing here takes it as input.
        XCTAssertEqual(PackAccess.unlocked(owned: [], freeClaim: nil, bundleActive: false), [])
    }

    func testOwnedClaimAndBundleUnlock() {
        XCTAssertTrue(PackAccess.isUnlocked(.ladder, owned: [.ladder], freeClaim: nil, bundleActive: false))
        XCTAssertFalse(PackAccess.isUnlocked(.steelrun, owned: [.ladder], freeClaim: nil, bundleActive: false))
        XCTAssertTrue(PackAccess.isUnlocked(.tracers, owned: [], freeClaim: .tracers, bundleActive: false))
        XCTAssertFalse(PackAccess.isUnlocked(.stocks, owned: [], freeClaim: .tracers, bundleActive: false))
        XCTAssertEqual(PackAccess.unlocked(owned: [], freeClaim: nil, bundleActive: true), Set(PackID.allCases),
                       "Player Won unlocks every pack, including ones added later")
    }

    func testFreeClaimRules() {
        XCTAssertTrue(PackAccess.canClaimFree(.ladder, existingClaim: nil, owned: []))
        XCTAssertFalse(PackAccess.canClaimFree(.ladder, existingClaim: .tracers, owned: []), "one pick, never changed")
        XCTAssertFalse(PackAccess.canClaimFree(.ladder, existingClaim: nil, owned: [.ladder]), "do not waste it on an owned pack")
    }

    func testOnlyTheStarterNeedsTheRange() {
        XCTAssertTrue(PackAccess.canStartMatch(onRange: nil, unlocked: []))
        XCTAssertFalse(PackAccess.canStartMatch(onRange: .ladder, unlocked: []))
        XCTAssertTrue(PackAccess.canStartMatch(onRange: .ladder, unlocked: [.ladder]))
    }
}

private final class MemoryClaim: FreeClaimStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?
    init(_ value: String? = nil) { self.value = value }
    func read() -> String? { lock.lock(); defer { lock.unlock() }; return value }
    func write(_ slug: String) { lock.lock(); value = slug; lock.unlock() }
}

final class FreeClaimLedgerTests: XCTestCase {
    func testClaimWritesEverywhereOnceAndNeverChanges() {
        let a = MemoryClaim(), b = MemoryClaim()
        let ledger = FreeClaimLedger(stores: [a, b])
        XCTAssertNil(ledger.current())
        XCTAssertTrue(ledger.claim(.nightfall))
        XCTAssertEqual(a.read(), "nightfall"); XCTAssertEqual(b.read(), "nightfall")
        XCTAssertFalse(ledger.claim(.ladder))
        XCTAssertEqual(ledger.current(), .nightfall)
    }

    func testReinstallRecoversFromEitherStoreAndHeals() {
        let keychain = MemoryClaim(), cloud = MemoryClaim("steelrun")
        let ledger = FreeClaimLedger(stores: [keychain, cloud])
        XCTAssertEqual(ledger.current(), .steelrun)
        XCTAssertEqual(keychain.read(), "steelrun", "the missing store is repaired")
    }

    func testFirstStoreWinsAndGarbageIsIgnored() {
        let keychain = MemoryClaim("tracers"), cloud = MemoryClaim("ladder")
        XCTAssertEqual(FreeClaimLedger(stores: [keychain, cloud]).current(), .tracers)
        XCTAssertEqual(cloud.read(), "tracers")
        let junk = MemoryClaim("not-a-pack"), good = MemoryClaim("stocks")
        XCTAssertEqual(FreeClaimLedger(stores: [junk, good]).current(), .stocks)
    }
}

final class PackUnlockCacheTests: XCTestCase {
    func testRoundTrip() {
        let suite = "PackUnlockCacheTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var cache = PackUnlockCache(defaults: defaults)
        XCTAssertEqual(cache.unlocked, [])
        cache.unlocked = [.tracers, .ladder]
        cache.owned = [.tracers]
        XCTAssertEqual(PackUnlockCache(defaults: defaults).unlocked, [.tracers, .ladder])
        XCTAssertEqual(PackUnlockCache(defaults: defaults).owned, [.tracers], "bought and effective are kept apart")
    }
}

final class RangeCatalogTests: XCTestCase {
    func testEveryRangePackHasAValidDefinition() {
        for pack in PackID.rangePacks {
            let def = try! XCTUnwrap(RangeCatalog.definition(for: pack), "\(pack) needs a range")
            XCTAssertEqual(def.pack, pack)
            XCTAssertFalse(def.steps.isEmpty)
            for step in def.steps {
                XCTAssertTrue(RangeCatalog.distanceBounds.contains(step.distanceMeters), "\(pack) \(step.distanceMeters)")
                XCTAssertLessThanOrEqual(abs(step.crossWindMetersPerSecond), 5.0, "wind stays within the free range's maximum")
            }
        }
        for pack in PackID.gearPacks { XCTAssertNil(RangeCatalog.definition(for: pack)) }
    }

    func testNoShippedRangeHasAnimals() {
        XCTAssertEqual(PackID.allCases.filter(\.containsAnimalTargets), [])
    }

    func testSteelRunIsAllSteel() {
        let def = try! XCTUnwrap(RangeCatalog.definition(for: .steelrun))
        XCTAssertTrue(def.steps.allSatisfy { $0.target == .steelPlate })
    }

    private func match(_ pack: PackID?, _ format: MatchFormat = .classic, seed: UInt64 = 7) -> Match {
        Match(format: format, player1: .localGuest, player2: .localChallenger, rangeSeed: seed, rangePack: pack?.rawValue)
    }

    private func shot(at station: ShotStation) -> Shot {
        Shot(endIndex: 0, shotIndex: 0, station: station, chosenHoldoverYards: 200,
             aimOffset: AimOffset(xMeters: 0, yMeters: 0), hitPoint: HitPoint(xMeters: 0, yMeters: 0),
             score: 10, holdSeconds: 1)
    }

    func testStationsAreIdenticalForBothClientsRegardlessOfSeed() {
        for pack in PackID.rangePacks {
            let a = RangeBuilder.stations(for: match(pack, seed: 1))
            let b = RangeBuilder.stations(for: match(pack, seed: 999))
            XCTAssertEqual(a, b)
            XCTAssertEqual(a.count, MatchFormat.classic.endsCount * MatchFormat.classic.shotsPerEnd)
        }
    }

    func testLadderClimbsAndCrosswindSwingsBothWays() {
        let ladder = RangeBuilder.stations(for: match(.ladder, .quickfire)).map(\.distanceMeters)
        XCTAssertEqual(ladder.count, 9)
        XCTAssertEqual(Array(ladder.prefix(8)), (1...8).map { Double($0) * 100 * RangeCatalog.yard })
        let wind = RangeBuilder.stations(for: match(.crosswind, .quickfire)).map(\.wind)
        XCTAssertTrue(wind.contains { $0.headingRadians > 0 } && wind.contains { $0.headingRadians < 0 })
    }

    func testScenesAreFixedPerRange() {
        let night = RangeBuilder.stations(for: match(.nightfall))
        XCTAssertTrue(night.allSatisfy { $0.timeOfDay == .night && $0.sceneTheme == .forestClearing })
    }

    func testFreeRangeIsUntouchedAndUnknownSlugFallsBack() {
        let plain = Match(format: .classic, player1: .localGuest, player2: .localChallenger, rangeSeed: 42)
        var unknown = plain; unknown.rangePack = "from-a-newer-build"
        XCTAssertEqual(RangeBuilder.stations(for: plain), RangeBuilder.stations(for: unknown))
        XCTAssertNil(plain.rangePack)
    }

    func testOldPayloadsDecodeWithoutARange() throws {
        let m = match(.steelrun)
        let data = try JSONEncoder().encode(m)
        XCTAssertEqual(try JSONDecoder().decode(Match.self, from: data).rangePack, "steelrun")
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json.removeValue(forKey: "rangePack")
        let legacy = try JSONSerialization.data(withJSONObject: json)
        XCTAssertNil(try JSONDecoder().decode(Match.self, from: legacy).rangePack)
    }

    func testRangeMatchesNeverCountForGlobalBoards() {
        XCTAssertTrue(match(nil).countsForGlobalBoards)
        for pack in PackID.rangePacks { XCTAssertFalse(match(pack).countsForGlobalBoards) }
    }

    func testRangesStayPlayableForEveryoneButAnimalModesStayGated() {
        for pack in PackID.rangePacks {
            XCTAssertTrue(ContentGate.isMatchPlayable(match(pack), isAdultVerified: false), "\(pack)")
            XCTAssertEqual(ContentGate.sanitizedRange(pack, isAdultVerified: false), pack)
        }
        XCTAssertEqual(ContentGate.allowedRangePacks(isAdultVerified: false), PackID.rangePacks)
        // A range pack overrides the mode: an animals-mode match on a pack range has no animals.
        let m = Match(format: .classic, player1: .localGuest, player2: .localChallenger, targetMode: .animalsOnly, rangePack: "ladder")
        XCTAssertFalse(m.containsAnimalTargets)
        XCTAssertTrue(ContentGate.isMatchPlayable(m, isAdultVerified: false))
        let plain = Match(format: .classic, player1: .localGuest, player2: .localChallenger, targetMode: .animalsOnly)
        XCTAssertFalse(ContentGate.isMatchPlayable(plain, isAdultVerified: false))
    }

    /// Every mode on every range: a recorded shot at an animal gates the match and keeps the payload from decoding.
    func testAnimalShotsAreGatedAndRefusedOnRangesWithoutAnimals() throws {
        for mode in TargetMode.allCases {
            for pack in PackID.rangePacks {
                var m = Match(format: .classic, player1: .localGuest, player2: .localChallenger,
                              targetMode: mode, rangeSeed: 7, rangePack: pack.rawValue)
                let own = RangeBuilder.stations(for: m)[0]
                m.shotsByPlayer[.two] = [shot(at: own)]
                XCTAssertTrue(ContentGate.isMatchPlayable(m, isAdultVerified: false), "\(mode) on \(pack)")
                XCTAssertNoThrow(try JSONDecoder().decode(Match.self, from: JSONEncoder().encode(m)), "\(mode) on \(pack)")

                let animal = RangeBuilder.stations(for: Match(format: .classic, player1: .localGuest, player2: .localChallenger,
                                                              targetMode: .animalsOnly, rangeSeed: 7))[0]
                m.shotsByPlayer[.two] = [shot(at: animal)]
                XCTAssertTrue(m.containsAnimalTargets, "\(mode) on \(pack)")
                XCTAssertFalse(ContentGate.isMatchPlayable(m, isAdultVerified: false), "\(mode) on \(pack)")
                XCTAssertThrowsError(try JSONDecoder().decode(Match.self, from: JSONEncoder().encode(m)), "\(mode) on \(pack)")
            }
        }
    }

    /// The 3D Animals mode without a range keeps its own shots, for players who may see them.
    func testAnimalModeMatchKeepsItsRecordedShots() throws {
        var m = Match(format: .classic, player1: .localGuest, player2: .localChallenger, targetMode: .animalsOnly, rangeSeed: 7)
        m.shotsByPlayer[.two] = [shot(at: RangeBuilder.stations(for: m)[0])]
        let decoded = try JSONDecoder().decode(Match.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(decoded, m)
        XCTAssertTrue(ContentGate.isMatchPlayable(decoded, isAdultVerified: true))
        XCTAssertFalse(ContentGate.isMatchPlayable(decoded, isAdultVerified: false))
    }

    func testRangeMatchPlaysToCompletion() {
        // The engine consumes range stations like any others.
        let m = match(.ladder, .quickfire)
        XCTAssertEqual(RangeBuilder.stations(for: m).count, 9)
    }
}

final class GearCatalogTests: XCTestCase {
    func testFreeAndPaidTracersAreDisjoint() {
        XCTAssertTrue(Set(GearCatalog.freeTracers).isDisjoint(with: GearCatalog.paidTracers))
        XCTAssertEqual(GearCatalog.freeTracers.count, 5, "every trail colour that shipped before packs stays free")
    }

    func testTracerFallsBackWithoutOverwriting() {
        XCTAssertEqual(GearCatalog.effectiveTracer(saved: "teal", unlocked: []), "amber")
        XCTAssertEqual(GearCatalog.effectiveTracer(saved: "teal", unlocked: [.tracers]), "teal")
        XCTAssertEqual(GearCatalog.effectiveTracer(saved: "red", unlocked: []), "red")
        XCTAssertEqual(GearCatalog.effectiveTracer(saved: "teal", unlocked: [.ladder]), "amber", "another pack does not unlock tracers")
    }

    func testStockFinishRules() {
        XCTAssertNil(GearCatalog.StockFinish.standard.hex)
        for f in GearCatalog.StockFinish.allCases where f.isPaid { XCTAssertEqual(f.hex?.count, 6) }
        XCTAssertEqual(GearCatalog.effectiveFinish(saved: "gold", unlocked: []), .standard)
        XCTAssertEqual(GearCatalog.effectiveFinish(saved: "gold", unlocked: [.stocks]), .gold)
        XCTAssertEqual(GearCatalog.effectiveFinish(saved: "garbage", unlocked: [.stocks]), .standard)
        XCTAssertEqual(GearCatalog.rifleHex(finishRaw: "gold", unlocked: [], defaultHex: "AABBCC"), "AABBCC")
        XCTAssertEqual(GearCatalog.rifleHex(finishRaw: "gold", unlocked: [.stocks], defaultHex: "AABBCC"), "C9A227")
        XCTAssertEqual(GearCatalog.rifleHex(finishRaw: "standard", unlocked: [.stocks], defaultHex: "AABBCC"), "AABBCC")
    }
}
