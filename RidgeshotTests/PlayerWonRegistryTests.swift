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
