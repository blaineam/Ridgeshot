import XCTest
import StoreKit
import StoreKitTest
import RidgeshotCore
@testable import Ridgeshot

/// Run on its own, before the other unit suites (`storekit-prime` in soren.config.mjs). On a simulator that has never
/// run a StoreKit test, the first test process gets its products but `Product.purchase()` never returns; the next
/// process buys normally. This one opens the local store and buys nothing.
@MainActor
final class StoreKitPrimeTests: XCTestCase {
    func testLocalStoreLists() async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Ridgeshot.storekit")
        let session = try SKTestSession(contentsOf: url)
        session.disableDialogs = true
        let ids = PackID.allCases.map(\.productID)
        let products = try await Product.products(for: ids)
        XCTAssertEqual(products.count, ids.count, "every pack must be on sale")
    }
}
