import XCTest
import MillerSuite
@testable import Ridgeshot

/// The Player Won hookup builds its catalog from the registry bundled in the app (the public
/// MillerSuite package no longer lists the apps). A missing or empty registry would silently
/// disable Player Won for everyone, so the shipped file is checked here.
final class PlayerWonRegistryTests: XCTestCase {
    func testBundledRegistryCoversThisGameAndIsAGame() {
        let catalog = PlayerWonEntitlement.catalog
        XCTAssertFalse(catalog.sellingBundleIDs.isEmpty, "bundled miller-suite-registry.json is missing or invalid")
        XCTAssertTrue(catalog.sellingBundleIDs.contains(PackBundle.id))
        XCTAssertEqual(catalog.family(of: PackBundle.id), .game)
    }

    func testRegistryJSONDecodesIntoAFamilyMap() throws {
        let json = #"{"games":["com.example.g"],"utilities":["com.example.u"]}"#.data(using: .utf8)!
        let catalog = try SuiteCatalog(registryJSON: json)
        XCTAssertEqual(catalog.family(of: "com.example.g"), .game)
        XCTAssertEqual(catalog.family(of: "com.example.u"), .utility)
        XCTAssertNil(catalog.family(of: "com.example.other"))
    }

    func testGarbageRegistryFailsClosedToAnEmptyCatalog() {
        XCTAssertThrowsError(try SuiteCatalog(registryJSON: Data("nope".utf8)))
        XCTAssertTrue(SuiteCatalog().sellingBundleIDs.isEmpty)
    }

    func testProductIDsAreTheTwoGameTiersTimesTwoPeriodsPlusTheLifetime() {
        XCTAssertEqual(PlayerWonEntitlement.sellableProductIDs.count, 5)
        XCTAssertTrue(PlayerWonEntitlement.sellableProductIDs.allSatisfy { SuiteProductID.parse($0) != nil })
    }
}

// MARK: - Plan sharing

/// What one app of the Suite keeps in the keychain, the others read, whichever of the two places they first
/// shipped with. Needs a build signed with the app's entitlements.
@MainActor
final class PlanSharingTests: XCTestCase {
    private let places = [
        KeychainEntitlementStore(accessGroup: "8ZVSPZYSVF.com.blainemiller.suite",
                                 service: "com.blainemiller.suite.entitlement", dataProtection: true),
        KeychainEntitlementStore(accessGroup: "8ZVSPZYSVF.com.blainemiller.suite.entitlement", service: "suite",
                                 dataProtection: true),
    ]
    /// Not signed by Apple, so no app ever trusts it.
    private let plan = SuiteEntitlement(tier: .suite, productID: "test", sourceBundleID: "test",
                                        originalTransactionID: "plan-sharing-test",
                                        expiresAt: Date(timeIntervalSince1970: 4_000_000_000), willAutoRenew: false,
                                        environment: .xcode, transactionJWS: "unsigned-test")

    private var mine: [any SuiteEntitlementStore] { PlayerWonEntitlement.suiteStores.filter { $0.name != "cloudkit" } }

    private func empty() async throws {
        for place in places { try await place.clear() }
    }

    func testTheBuildSaysWhereThePlansAre() {
        XCTAssertEqual(SuiteSharing.keychainGroup, "com.blainemiller.suite")
        XCTAssertEqual(SuiteSharing.legacyKeychainGroup, "com.blainemiller.suite.entitlement")
        XCTAssertEqual(SuiteSharing.cloudContainer, "iCloud.com.blainemiller.suite")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: SuiteSharing.cloudInfoKey) as? Bool, true)
        XCTAssertEqual(SuiteSharing.configurationProblems(), [])
    }

    func testReadsAPlanKeptInEitherPlace() async throws {
        for (index, place) in places.enumerated() {
            try await empty()
            try await place.save(plan)
            var found = false
            for store in mine where try await store.load() == plan { found = true }
            XCTAssertTrue(found, "a plan kept only in place \(index) was not read")
        }
        try await empty()
    }

    func testKeepsAPlanInBothPlaces() async throws {
        try await empty()
        for store in mine { try await store.save(plan) }
        for (index, place) in places.enumerated() {
            let kept = try await place.load()
            XCTAssertEqual(kept, plan, "nothing was kept in place \(index)")
        }
        try await empty()
    }
}
